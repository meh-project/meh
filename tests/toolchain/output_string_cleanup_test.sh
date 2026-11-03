#!/bin/sh
set -eu
compiler=${1:?usage: output_string_cleanup_test.sh COMPILER STDLIB}
stdlib=${2:?usage: output_string_cleanup_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-output-string-cleanup.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
cat > "$tmp/expected.stdout" <<'OUT'
int 129
uint 18446744073709551615
float 1.5
borrowed fresh text
fresh fresh text
borrowed again fresh text
OUT
cat > "$tmp/expected.stderr" <<'OUT'
stderr 42 fresh text
meh leak report: 0 object(s) never freed (0 bytes total)
OUT
for backend in $backends; do
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$root/tests/toolchain/fixtures/output_string_cleanup/main.meh" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1 || {
		cat "$tmp/$backend.build.log" >&2; exit 1;
	}
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr" || {
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; exit 1;
	}
	for stream in stdout stderr; do
		if ! cmp "$tmp/expected.$stream" "$tmp/$backend.$stream"; then
			cat "$tmp/$backend.$stream" >&2; exit 1;
		fi
	done
	printf 'output_string_cleanup_test: %s passed\n' "$backend"
done
