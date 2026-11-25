#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: wasm_asan_ir_test.sh COMPILER}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-wasm-asan-ir.XXXXXX")
trap 'result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf "WASI ASan artefacts: %s\n" "$tmp" >&2; fi' EXIT
trap 'exit 1' HUP INT TERM
llvm_opt=$(sh "$root/scripts/llvm-tool.sh" opt)
export MEH_CACHE_DIR="$tmp/cache"

cat > "$tmp/main.meh" <<'MEH'
fn main() int64
{
	unsafe
	{
		p = rawAlloc(8)
		rawStore64(p, 0, 42)
		value = rawLoad64(p, 0)
		rawFree(p)
		ret value
	}
}
MEH
"$compiler" emit-ir "$tmp/main.meh" --stdlib "$root/stdlib" --target=wasm32-unknown-wasi \
	--runtime full --sanitize=address -o "$tmp/sanitised.ll"
"$llvm_opt" -passes=verify -disable-output "$tmp/sanitised.ll"
awk '/^define .*@meh\.user\.main\(/ { body=1 } body { print } /^}/ { body=0 }' "$tmp/sanitised.ll" > "$tmp/main.ll"
grep -Eq 'call .*@__asan_report_load8\(i32 ' "$tmp/main.ll"
grep -Eq 'call .*@__asan_report_store8\(i32 ' "$tmp/main.ll"
printf 'LLVM ASan instrumented WASI user loads and stores\n'
