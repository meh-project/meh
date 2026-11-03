#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
mehc=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-ir-structure.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "ir_structure_test: $*" >&2
	exit 1
}

[ -x "$mehc" ] || fail "stage1 compiler not found: $mehc"
llvm_opt=${LLVM_OPT:-}
if [ -z "$llvm_opt" ]; then
	for candidate in "$(command -v opt 2>/dev/null || true)" \
		/opt/homebrew/opt/llvm/bin/opt \
		/opt/homebrew/opt/llvm@23/bin/opt \
		/usr/local/opt/llvm/bin/opt \
		/usr/lib/llvm-23/bin/opt
	do
		if [ -x "$candidate" ]; then
			llvm_opt="$candidate"
			break
		fi
	done
fi
[ -x "$llvm_opt" ] || fail "LLVM opt not found"

emit_and_verify()
{
	name=$1
	fixture=$2
	shift 2
	output="$tmp/$name.ll"
	case "$fixture" in /*) ;; *) fixture="$root/$fixture" ;; esac
	MEH_CACHE_DIR="$tmp/cache"  \
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		"$mehc" emit-ir "$fixture" --profile-symbols "$@" -o "$output" --force \
			>/dev/null || fail "could not emit $name IR"
	"$llvm_opt" -passes=verify -disable-output "$output" \
		|| fail "$name IR failed LLVM verification"
	echo "$output"
}

native=$(emit_and_verify native-interface examples/types/interfaces.meh)
grep -q '^target triple = "' "$native" || fail "native target triple missing"
grep -q 'define .*@mehfn.AreaOf' "$native" || fail "interface function missing"
grep -q '@itab.Shape.Circle' "$native" || fail "Circle interface table missing"
grep -q '@itab.Shape.Square' "$native" || fail "Square interface table missing"
if grep -Eq 'extractvalue %meh\.iface [^,]+, i(32|64) ' "$native"; then
	fail "interface extractvalue uses a typed LLVM index"
fi

module_coro=$(emit_and_verify module-coro tests/toolchain/fixtures/module_coro/main.meh)
grep -q 'define void @mehfn.modulecoro.worker' "$module_coro" \
	|| fail "module coroutine target missing"
grep -q 'call void @mehfn.modulecoro.worker' "$module_coro" \
	|| fail "coroutine wrapper did not use the module-qualified target"

linux=$(emit_and_verify linux-structural examples/basics/strings.meh -T linux/x86_64)
grep -q '^target triple = "x86_64-unknown-linux-gnu"' "$linux" \
	|| fail "Linux target triple missing"
grep -q '^define i32 @main' "$linux" || fail "Linux entry point missing"

wasm=$(emit_and_verify wasm-structural examples/basics/strings.meh -T wasm32-wasi)
grep -q '^target triple = "wasm32-unknown-wasi"' "$wasm" \
	|| fail "WASM target triple missing"
if grep -Eq 'call .*@(strlen|meh_syscall6)\(' "$wasm"; then
	fail "WASM IR depends on a host strlen/syscall"
fi
grep -q '@const.str.data' "$wasm" || fail "WASM static string data missing"

append=$(emit_and_verify string-append-chain "$MEH_BENCH_ROOT/strings/meh/concat.meh")
grep -q 'call ptr @mehfn.strAppend' "$append" \
	|| fail "string append chain was not lowered to strAppend"

echo "ir_structure_test: ok"
