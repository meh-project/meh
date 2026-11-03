#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_literal_append_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_literal_append_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'literal_append_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-literal-append.XXXXXX")
cleanup()
{
	rc=$?
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"; else echo "literal_append_test: logs preserved in $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'literal append: nil/growth, widths, aliases, field lifetimes and argument replacement passed\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in native llvm; do
	selected=''
	if [ "$backend" = llvm ]; then selected=llvm; fi
	for opt in 0 2; do
		name=$backend-O$opt
		if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmp/cache-$backend" \
			"$timeout" -k 5 240 "$compiler" build "$root/tests/toolchain/fixtures/literal_append.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib "-O$opt" \
			--force -o "$tmp/$name" > "$tmp/$name.build.log" 2>&1; then
			cat "$tmp/$name.build.log" >&2
			exit 1
		fi
		if ! MEH_LEAK=1 "$timeout" -k 5 30 "$tmp/$name" > "$tmp/$name.stdout" 2> "$tmp/$name.stderr"; then
			cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
			exit 1
		fi
		cmp "$tmp/expected.stdout" "$tmp/$name.stdout"
		cmp "$tmp/expected.stderr" "$tmp/$name.stderr"
	done
done
echo 'literal_append_test: native/LLVM O0/O2 ownership and zero-leak checks passed'
