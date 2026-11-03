#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM

fail()
{
	echo "kernel_lifecycle_test: $*" >&2
	exit 1
}

find_tool()
{
	name=$1
	for candidate in "$(command -v "$name" 2>/dev/null || true)" \
		"/opt/homebrew/opt/llvm/bin/$name" \
		"/opt/homebrew/opt/llvm@23/bin/$name" \
		"/usr/local/opt/llvm/bin/$name" \
		"/usr/lib/llvm-23/bin/$name"
	do
		if [ -x "$candidate" ]; then
			echo "$candidate"
			return 0
		fi
	done
	fail "LLVM $name not found"
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
fixture="$root/tests/toolchain/fixtures/freestanding/kernel_lifecycle.meh"
none_ld="$root/tests/toolchain/fixtures/freestanding/kernel.ld"
minimal_ld="$root/tests/toolchain/fixtures/freestanding/kernel_minimal.ld"
llvm_nm=$(find_tool llvm-nm)

# The bootstrap only needs to understand this ordinary standard-library module;
# freestanding code generation is owned by the self-hosted compiler.
MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmpd/stage1-cache" \
	"$seed" check "$fixture" --stdlib "$root/stdlib" >"$tmpd/stage1.log" 2>&1 \
	|| { cat "$tmpd/stage1.log" >&2; fail "stage1 could not type-check lifecycle fixture"; }

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmpd/stage2-cache" \
	"$seed" build "$root/mehc" --stdlib "$root/stdlib" -o "$tmpd/mehc" --force \
		>"$tmpd/stage2.log" 2>&1 \
	|| { cat "$tmpd/stage2.log" >&2; fail "could not build self-hosted compiler"; }

build_fixture()
{
	mode=$1
	linker_script=$2
	output=$3
	MEH_CACHE_DIR="$tmpd/cache-$mode" "$tmpd/mehc" build "$fixture" \
		--stdlib "$root/stdlib" --freestanding -T none/arm64 \
		--linker-script "$linker_script" "--runtime=$mode" -o "$output" --force \
		>"$tmpd/build-$mode.log" 2>&1 \
		|| { cat "$tmpd/build-$mode.log" >&2; fail "$mode freestanding lifecycle build failed"; }
	[ -s "$output.elf" ] || fail "$mode lifecycle ELF is missing"
	[ -z "$("$llvm_nm" --undefined-only "$output.elf")" ] \
		|| fail "$mode lifecycle ELF has undefined symbols"
}

build_fixture none "$none_ld" "$tmpd/lifecycle-none"
build_fixture minimal "$minimal_ld" "$tmpd/lifecycle-minimal"

MEH_CACHE_DIR="$tmpd/ir-cache" "$tmpd/mehc" emit-ir "$fixture" \
	--stdlib "$root/stdlib" --freestanding -T none/arm64 \
	--linker-script "$none_ld" --runtime=none -o "$tmpd/lifecycle.ll" --force \
	>"$tmpd/ir.log" 2>&1 \
	|| { cat "$tmpd/ir.log" >&2; fail "could not emit freestanding lifecycle IR"; }

grep -q '@itab.Platform.Arm64Platform' "$tmpd/lifecycle.ll" \
	|| fail "lifecycle implementation has no Platform interface table"
if grep -Eq 'mehfn\.(classAlloc|retain|release|weak|runtimeRaw)' "$tmpd/lifecycle.ll"; then
	fail "lifecycle IR references hosted ownership runtime symbols"
fi
if grep -q '@meh.root.home' "$tmpd/lifecycle.ll"; then
	fail "freestanding lifecycle IR contains the hosted frame-root helper"
fi

extract_wrapper()
{
	symbol=$1
	awk -v symbol="$symbol" '
		BEGIN { found = 0 }
		!found && /^define / && index($0, symbol) { found = 1 }
		found { print; if ($0 == "}") exit }
		END { if (!found) exit 1 }
	' "$tmpd/lifecycle.ll" >"$tmpd/$symbol.ll" \
		|| fail "could not find $symbol wrapper"
}

for wrapper in kernel.Initialise kernel.Idle kernel.Wake kernel.Clock kernel.StartCPU
do
	extract_wrapper "@mehfn.$wrapper("
	body="$tmpd/@mehfn.$wrapper(.ll"
	grep -q 'extractvalue %meh.iface' "$body" \
		|| fail "$wrapper does not unpack Platform"
	grep -q 'getelementptr ptr' "$body" \
		|| fail "$wrapper does not dispatch through Platform's interface table"
	grep -Eq 'call (void|i1|i64) %t[0-9]+' "$body" \
		|| fail "$wrapper has no indirect Platform call"
done

grep -q 'kernel.Wake(%meh.iface .*i64 7)' "$tmpd/lifecycle.ll" \
	|| fail "lifecycle fixture did not target Wake CPU 7"
grep -q 'kernel.StartCPU(%meh.iface .*i64 1' "$tmpd/lifecycle.ll" \
	|| fail "lifecycle fixture lacks successful StartCPU request"
grep -q 'kernel.StartCPU(%meh.iface .*i64 2' "$tmpd/lifecycle.ll" \
	|| fail "lifecycle fixture lacks failed StartCPU request"

grep -q 'define ptr @memset(' "$tmpd/lifecycle.ll" \
	|| fail "runtime=none IR does not define memset"
if grep -q 'declare ptr @memset(' "$tmpd/lifecycle.ll"; then
	fail "runtime=none IR declares external memset"
fi

cpu_project="$tmpd/cpu-project"
mkdir "$cpu_project"
cp "$root/tests/toolchain/fixtures/freestanding/ttbr0_el2.meh" "$cpu_project/kernel.meh"
cp "$root/tests/toolchain/fixtures/freestanding/start.S" "$cpu_project/start.S"
cp "$none_ld" "$cpu_project/kernel.ld"
cat >"$cpu_project/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("test/freestanding-cpu")
	k = p.Binary("kernel")
	k.Source("kernel.meh")
	k.CompileFlags("release", "-mcpu=cortex-a76")
	k.Kernel("kernel.ld", "_start", "elf")
	g = p.Binary("kernel-gzip")
	g.Source("kernel.meh")
	g.CompileFlags("release", "-mcpu=cortex-a76")
	g.Kernel("kernel.ld", "_start", "gzip")
	mehk.AddProject(p)
}
EOF
MEH_CACHE_DIR="$tmpd/cpu-cache" "$tmpd/mehc" build "$cpu_project" --stdlib "$root/stdlib" -v \
	>"$tmpd/cpu.log" 2>&1 \
	|| { cat "$tmpd/cpu.log" >&2; fail "declarative cortex-a76 system-register fixture failed"; }
grep -q -- '-mcpu=cortex-a76' "$tmpd/cpu.log" \
	|| fail "declarative CompileFlags did not reach freestanding llc"
[ -z "$("$llvm_nm" --undefined-only "$cpu_project/kernel.elf")" ] \
	|| fail "runtime=none CPU fixture ELF has undefined symbols"
gzip -t "$cpu_project/kernel-gzip.img" \
	|| fail "freestanding gzip image is invalid"
gzip -dc "$cpu_project/kernel-gzip.img" >"$tmpd/kernel-gzip.raw"
llvm_objcopy=$(find_tool llvm-objcopy)
"$llvm_objcopy" -O binary "$cpu_project/kernel.elf" "$tmpd/kernel.raw"
case $(od -An -tx1 -N2 "$tmpd/kernel.raw" | tr -d ' ') in
1f8b) fail "elf,raw target was replaced with gzip output" ;;
esac
cmp "$tmpd/kernel.raw" "$tmpd/kernel-gzip.raw" \
	|| fail "freestanding gzip image does not contain the validated raw image"

embed="$root/tests/toolchain/fixtures/freestanding/raw_embed.meh"
MEH_CACHE_DIR="$tmpd/embed-cache" "$tmpd/mehc" emit-ir "$embed" \
	--stdlib "$root/stdlib" --freestanding -T none/arm64 \
	--linker-script "$none_ld" --runtime=none -o "$tmpd/embed.ll" --force \
	>"$tmpd/embed.log" 2>&1 \
	|| { cat "$tmpd/embed.log" >&2; fail "raw embedded fixture failed"; }
grep -q '@meh.embed.data.0 = private unnamed_addr constant' "$tmpd/embed.ll" \
	|| fail "raw embedded data global is missing"
grep -q 'ptrtoint ptr @meh.embed.data.0 to i64' "$tmpd/embed.ll" \
	|| fail "raw embedded address was not lowered"
grep -q 'i64 21' "$tmpd/embed.ll" \
	|| fail "raw embedded size was not lowered"
if grep -q 'call void @mehfn.embedRegister' "$tmpd/embed.ll"; then
	fail "freestanding raw embed registers runtime state"
fi

compressed="$root/tests/toolchain/fixtures/freestanding/raw_embed_compressed.meh"
if MEH_CACHE_DIR="$tmpd/compressed-cache" "$tmpd/mehc" emit-ir "$compressed" \
	--stdlib "$root/stdlib" --freestanding -T none/arm64 \
	--linker-script "$none_ld" --runtime=none -o "$tmpd/compressed.ll" --force \
	>"$tmpd/compressed.log" 2>&1; then
	fail "compressed raw embedded access was accepted"
fi
grep -q 'requires @embed compression "none"' "$tmpd/compressed.log" \
	|| { cat "$tmpd/compressed.log" >&2; fail "compressed raw embed diagnostic is missing"; }

echo "kernel_lifecycle_test: ok"
