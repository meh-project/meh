#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
mehc=${1:-${MEH_COMPILER:-${MEH_STAGE1:-$root/mehc/mehc}}}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/meh-wasm-ir.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmpd"; else printf 'WASM IR artefacts: %s\n' "$tmpd" >&2; fi; }
trap cleanup EXIT

llvm_mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc "${LLVM_MC:-}" wasm32-wasi)
llvm_nm=$(sh "$root/scripts/llvm-tool.sh" llvm-nm "${LLVM_NM:-}" wasm32-wasi)
llvm_opt=$(sh "$root/scripts/llvm-tool.sh" opt "${LLVM_OPT:-}" wasm32-wasi)
llvm_llc=$(sh "$root/scripts/llvm-tool.sh" llc "${LLVM_LLC:-}" wasm32-wasi)
wasm_ld=$(sh "$root/scripts/llvm-tool.sh" wasm-ld "${WASM_LD:-}" wasm32-wasi)
node=${NODE:-$(command -v node || true)}
[ -x "$node" ] || { echo 'Node is required to execute the WASM frame contract' >&2; exit 1; }
if ! "$llvm_mc" -triple=wasm32 -filetype=obj \
	"$root/stdlib/runtime/asm/wasm_alloc_wasm32.s" \
	-o "$tmpd/wasm_alloc.o"; then
	echo "WASM allocator assembly did not assemble" >&2
	exit 1
fi
if ! "$llvm_nm" "$tmpd/wasm_alloc.o" 2>/dev/null | grep -q ' T meh_wasm_malloc$' || \
	! "$llvm_nm" "$tmpd/wasm_alloc.o" 2>/dev/null | grep -q ' T meh_wasm_free$'; then
	echo "WASM allocator object is missing its ABI symbols" >&2
	exit 1
fi
if ! "$llvm_mc" -triple=wasm32 -filetype=obj \
	"$root/stdlib/runtime/asm/wasm_wasi.s" \
	-o "$tmpd/wasm_wasi.o"; then
	echo "WASM WASI assembly did not assemble" >&2
	exit 1
fi
for symbol in meh_wasi_read meh_wasi_write meh_wasi_close
do
	if ! "$llvm_nm" "$tmpd/wasm_wasi.o" 2>/dev/null | grep -q " T $symbol$"; then
		echo "WASM WASI object is missing $symbol" >&2
		exit 1
	fi
done
for symbol in fd_read fd_write fd_close
do
	if ! "$llvm_nm" "$tmpd/wasm_wasi.o" 2>/dev/null | grep -q " U $symbol$"; then
		echo "WASM WASI object is missing direct import $symbol" >&2
		exit 1
	fi
done
if "$llvm_nm" "$tmpd/wasm_wasi.o" 2>/dev/null | grep -Eq ' U (read|write|close)$'; then
	echo "WASM WASI object depends on a libc stdio wrapper" >&2
	exit 1
fi
obj2yaml=$(command -v obj2yaml || true)
if [ -n "$obj2yaml" ]; then
	if ! "$obj2yaml" "$tmpd/wasm_wasi.o" >"$tmpd/wasm_wasi.yaml"; then
		echo "could not inspect WASM WASI object" >&2
		exit 1
	fi
	for import in fd_read fd_write fd_close
	do
		if ! grep -A2 -E "Module: +wasi_snapshot_preview1$" "$tmpd/wasm_wasi.yaml" | grep -q "Field: *$import$"; then
			echo "WASM WASI object has incorrect import module/name for $import" >&2
			exit 1
		fi
	done
fi

MEH_CACHE_DIR="$tmpd/cache" MEH_BACKEND=llvm \
	"$mehc" emit-ir "$root/examples/basics/strings.meh" \
		--stdlib "$root/stdlib" -T wasm32-wasi --profile-symbols -o "$tmpd/strings.ll" --force >/dev/null
"$llvm_opt" --passes=verify -disable-output "$tmpd/strings.ll"

if grep -Eq 'call .*@(strlen|meh_syscall6)\(' "$tmpd/strings.ll"; then
	echo "wasm IR unexpectedly depends on a host strlen/syscall" >&2
	exit 1
fi
if ! grep -Fq '= private unnamed_addr constant [6 x i8] c"Molly\00"' "$tmpd/strings.ll"; then
	echo "wasm IR did not emit static string data" >&2
	exit 1
fi

# Execute the actual platform accessor bodies without a WASI SDK or native
# context imports. Only the fixture's module name is localised.
sed 's/^@mod runtime$/@mod frameprobe/' "$root/stdlib/runtime/current_frame_wasm32.meh" > "$tmpd/frame.meh"
cat >> "$tmpd/frame.meh" <<'MEH'
fn FrameProbe() uint64 { ret meh_current_fp() }
fn CoroProbe() uint64 { ret meh_tls_coro_get() }
fn RuntimeFrameProbe() uint64 { ret runtimeCurrentFrame() }
fn RuntimeCoroProbe() uint64 { ret runtimeCurrentCoro() }
MEH
MEH_CACHE_DIR="$tmpd/cache" MEH_BACKEND=llvm "$mehc" emit-ir "$tmpd/frame.meh" --stdlib "$root/stdlib" \
	--freestanding --runtime none -T wasm32-wasi -o "$tmpd/frame.ll" --force >/dev/null
"$llvm_opt" --passes=verify "$tmpd/frame.ll" -o "$tmpd/frame.bc"
"$llvm_llc" -filetype=obj "$tmpd/frame.bc" -o "$tmpd/frame.o"
"$wasm_ld" --no-entry --export=mehfn.frameprobe.FrameProbe --export=mehfn.frameprobe.CoroProbe \
	--export=mehfn.frameprobe.RuntimeFrameProbe --export=mehfn.frameprobe.RuntimeCoroProbe "$tmpd/frame.o" -o "$tmpd/frame.wasm"
cat > "$tmpd/frame-check.cjs" <<'JS'
const fs = require('node:fs');
(async () => {
	const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
	if (WebAssembly.Module.imports(module).length) throw new Error('frame accessors acquired host imports');
	const instance = await WebAssembly.instantiate(module, {});
	for (const name of ['FrameProbe','CoroProbe','RuntimeFrameProbe','RuntimeCoroProbe']) {
		if (instance.exports['mehfn.frameprobe.'+name]() !== 0n) throw new Error(name+' is not the zero identity');
	}
})().catch(error => { console.error(error); process.exitCode=1; });
JS
"$node" "$tmpd/frame-check.cjs" "$tmpd/frame.wasm"

echo "wasm IR and executable frame/coroutine identity contracts: ok"
