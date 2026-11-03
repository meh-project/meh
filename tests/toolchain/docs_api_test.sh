#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-docs-api.XXXXXX")
cleanup() {
	rc=$?
	chmod 644 "$tmp/input/sample/hidden.meh" 2>/dev/null || :
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Docs API artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)
mkdir -p "$tmp/program" "$tmp/input/sample"
cp "$root/tests/toolchain/fixtures/docs_api.meh" "$tmp/program/main.meh"
printf 'fn Hidden() {}\n' > "$tmp/input/sample/hidden.meh"
find "$tmp/program" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$root/tests/docs/sample.meh" "$root/tests/docs/sample.json" >> "$tmp/frozen.sha256"
for backend in native llvm; do
	selection=
	set -- --linker mld
	if [ "$backend" = llvm ]; then
		selection=llvm
		set --
		if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- --linker "$MEH_TEST_LLVM_LINKER"; fi
	fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/program" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib "$@" -o "$tmp/$backend" > "$tmp/$backend-build.log" 2>&1 || { cat "$tmp/$backend-build.log" >&2; exit 1; }
	for mode in unreadable valid; do
		chmod 644 "$tmp/input/sample/hidden.meh"
		if [ "$mode" = unreadable ]; then
			chmod 000 "$tmp/input/sample/hidden.meh"
			if [ -r "$tmp/input/sample/hidden.meh" ]; then echo 'Unreadable fixture requires a non-root test user' >&2; exit 1; fi
		fi
		MEH_LEAK=1 "$limit" -k 2 20 "$tmp/$backend" "$root/tests/docs/sample.meh" "$root/tests/docs/sample.json" \
			"$tmp/input" "$tmp/$backend-$mode" "$mode" > "$tmp/$backend-$mode.stdout" 2> "$tmp/$backend-$mode.stderr" || { cat "$tmp/$backend-$mode.stdout" "$tmp/$backend-$mode.stderr" >&2; exit 1; }
		grep -q '^docs API passed$' "$tmp/$backend-$mode.stdout"
		printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
		cmp "$tmp/expected.stderr" "$tmp/$backend-$mode.stderr"
	done
	printf 'Documentation extraction and generation: %s passed\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
