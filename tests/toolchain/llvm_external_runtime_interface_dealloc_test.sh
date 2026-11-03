#!/bin/sh
set -eu

compiler=${1:?usage: llvm_external_runtime_interface_dealloc_test.sh COMPILER STDLIB}
stdlib=${2:?usage: llvm_external_runtime_interface_dealloc_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'llvm_external_runtime_interface_dealloc_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-llvm-interface-dealloc.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

MEH_BACKEND=llvm MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 90 "$compiler" \
	build "$MEH_BENCH_ROOT/darwin-arm64/interface_float_arguments.meh" \
	--stdlib "$stdlib" --force -o "$tmp/interface-float-arguments" > "$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	exit 1
}
printf 'interface float arguments ok\n' > "$tmp/expected.stdout"
"$timeout" -k 5 20 "$tmp/interface-float-arguments" > "$tmp/stdout" 2> "$tmp/stderr" || {
	cat "$tmp/stdout" "$tmp/stderr" >&2
	exit 1
}
cmp "$tmp/expected.stdout" "$tmp/stdout"
[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; exit 1; }
echo 'llvm_external_runtime_interface_dealloc_test: default external-runtime LLVM build and run passed'
