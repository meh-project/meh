#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) ;;
	*) echo 'darwin_arm64_affine_buffer_list_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac
compiler=${1:?usage: darwin_arm64_affine_buffer_list_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_affine_buffer_list_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_affine_buffer_list_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-affine-buffer-list.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
fixture="$MEH_BENCH_ROOT/darwin-arm64/affine_buffer_list.meh"
printf 'affine buffer list ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in llvm darwin-arm64; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 120 "$compiler" build "$fixture" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --sanitize=address --force \
		-o "$tmp/affine-buffer-list-$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		exit 1
	fi
	if ! MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/affine-buffer-list-$backend" \
		> "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		exit 1
	fi
	if ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" || \
		! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "darwin_arm64_affine_buffer_list_test: unexpected $backend output or leak report" >&2
		exit 1
	fi
done

for suffix in stdout stderr; do
	if ! cmp -s "$tmp/llvm.$suffix" "$tmp/darwin-arm64.$suffix"; then
		echo "darwin_arm64_affine_buffer_list_test: LLVM and direct $suffix differ" >&2
		exit 1
	fi
done
echo 'darwin_arm64_affine_buffer_list_test: direct and LLVM moved-buffer list storage, mutation, append and cleanup pass under ASan with zero leaks'
