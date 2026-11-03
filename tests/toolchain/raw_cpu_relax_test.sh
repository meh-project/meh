#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-raw-cpu-relax.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "raw cpu relax: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "stage1 compiler not found: $compiler"
llvm_opt=${LLVM_OPT:-$(command -v opt 2>/dev/null || true)}
llvm_llc=${LLVM_LLC:-$(command -v llc 2>/dev/null || true)}
[ -x "$llvm_opt" ] || fail "LLVM opt not found"
[ -x "$llvm_llc" ] || fail "LLVM llc not found"

emit_and_check()
{
	target=$1
	triple=$2
	tag=$(printf '%s' "$target" | tr '/' '-')
	ir="$tmp/$tag.ll"
	MEH_CACHE_DIR="$tmp/cache-$tag" \
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		"$compiler" emit-ir "$root/tests/toolchain/raw_cpu_relax.meh" \
			-T "$target" -o "$ir" --force >/dev/null \
		|| fail "could not emit $target IR"
	"$llvm_opt" -passes=verify -disable-output "$ir" \
		|| fail "$target IR failed LLVM verification"
	case "$target" in
		macos/arm64|linux/arm64)
			grep -q 'asm sideeffect "yield"' "$ir" || fail "$target IR lacks yield"
			;;
		macos/x86_64|linux/x86_64)
			grep -q 'asm sideeffect "pause"' "$ir" || fail "$target IR lacks pause"
			;;
	esac
	if grep -Eq '@meh(fn\.)?rawCpuRelax|call .*@rawCpuRelax' "$ir"; then
		fail "$target IR calls an external rawCpuRelax symbol"
	fi
	"$llvm_llc" -mtriple="$triple" "$ir" -o "$tmp/$tag.s" \
		|| fail "$target IR did not lower to assembly"
	case "$target" in
		macos/arm64|linux/arm64)
			grep -Eq '\byield\b' "$tmp/$tag.s" || fail "$target assembly lacks yield"
			;;
		macos/x86_64|linux/x86_64)
			grep -Eq '\bpause\b' "$tmp/$tag.s" || fail "$target assembly lacks pause"
			;;
	esac
}

emit_and_check macos/arm64 arm64-apple-macosx
emit_and_check macos/x86_64 x86_64-apple-macosx
emit_and_check linux/arm64 aarch64-unknown-linux-gnu
emit_and_check linux/x86_64 x86_64-unknown-linux-gnu

if  MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	"$compiler" check "$root/tests/reject/raw_cpu_relax_arity.meh" \
		>"$tmp/reject.out" 2>"$tmp/reject.err"; then
	fail "accepted rawCpuRelax with an argument"
fi
grep -q 'rawCpuRelax() accepts no arguments' "$tmp/reject.err" \
	|| fail "arity rejection lacked its diagnostic"

echo "raw cpu relax: ok"
