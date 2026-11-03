#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-scalar-helper-inline.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else echo "scalar helper inline artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
export MEH_CACHE_DIR="$tmp/cache"
fixture="$root/tests/toolchain/scalar_helper_inline.meh"
build() {
	local source=$1 output=$2
	shift 2
	if ! "$timeout_bin" -k 5 180 "$compiler" build "$source" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -Obalanced --force -o "$output" "$@" > "$output.build.log" 2>&1; then
		cat "$output.build.log" >&2; exit 1
	fi
}
for pipeline in stack locals neon llvm; do
	backend=''; selected=$pipeline
	if [[ $pipeline == llvm ]]; then backend=llvm; selected=neon; fi
	MEH_BACKEND=$backend MEH_ARM64_PIPELINE=$selected build "$fixture" "$tmp/$pipeline"
	MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/$pipeline" > "$tmp/$pipeline.stdout" 2> "$tmp/$pipeline.stderr"
	printf 'scalar helper inline ok\n' | cmp - "$tmp/$pipeline.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/$pipeline.stderr"
done
# Check complete global-symbol address ranges, including local branch labels.
cat > "$tmp/check.rb" <<'RUBY'
require 'open3'
objdump, object, mode = ARGV
symbols, error, status = Open3.capture3(objdump, '-t', object)
abort error unless status.success?
functions = symbols.lines.map(&:split).select { |r| r[1..3] == ['g', 'F', '__TEXT,__text'] }
def calls(objdump, object, functions, name)
 row = functions.find { |r| r[4] == "_#{name}" }; abort "missing #{name}" unless row
 start = row[0].to_i(16)
 finish = functions.map { |r| r[0].to_i(16) }.select { |a| a > start }.min
 args = [objdump, '-dr', "--start-address=#{start}"]
 args << "--stop-address=#{finish}" if finish
 text, error, status = Open3.capture3(*args, object); abort error unless status.success?
 text.scan(/ARM64_RELOC_BRANCH26\s+(\S+)/).flatten + text.scan(/\b(?:bl|b)\s+[^\n]*<(_[^>]+)>/).flatten
end
if mode == 'pressure'
 abort 'high-pressure caller was expanded' unless calls(objdump,object,functions,'pressureCaller').include?('_inlineRotate')
 exit
end
pairs = {'inlineCalls'=>'inlineBinding', 'inlineConditional'=>'inlineBranch',
 'inlineUnsigned'=>'inlineElse', 'inlineRotated'=>'inlineRotate',
 'inlineDivided'=>'inlineConstant', 'inlineMemory'=>'inlineHash',
 'inlineFlagCaller'=>'inlineGlobalFlag', 'inlinePolicyCaller'=>'inlinePolicyFlag',
 'inlinePointerCaller'=>'inlinePointer', 'inlineStoreCaller'=>'inlineStoreWord',
 'inlineGuardedStoreCaller'=>'inlineStoreGuarded', 'inlineByteStoreCaller'=>'inlineStoreByte',
 'inlineHalfStoreCaller'=>'inlineStoreHalf', 'inlinePartStoreCaller'=>'inlineStorePart'}
pairs.each do |caller, callee|
 found = calls(objdump, object, functions, caller).include?("_#{callee}")
 abort "#{mode}: unexpected #{caller} -> #{callee}: #{found}" unless found == (mode != 'ordinary')
end
if mode == 'ordinary'
 abort 'volatile store was expanded' unless calls(objdump,object,functions,'inlineVolatileStoreCaller').include?('_inlineStoreVolatile')
 abort 'store argument effect was expanded' unless calls(objdump,object,functions,'inlineStoreEffectArgument').include?('_inlineStoreWord')
 abort 'store builtin was captured by the caller' unless calls(objdump,object,functions,'inlineStoreHygiene').include?('_inlineStoreWord')
 abort 'narrow store parameter was expanded' unless calls(objdump,object,functions,'inlineNarrowStoreCaller').include?('_inlineStoreNarrow')
 abort 'managed store parameter was expanded' unless calls(objdump,object,functions,'inlineOwnedStoreCaller').include?('_inlineStoreOwned')
 abort 'nonliteral constant initializer was expanded' unless calls(objdump,object,functions,'inlineComputedCaller').include?('_inlineComputedPointer')
 abort 'duplicated memory binding was expanded' unless calls(objdump,object,functions,'inlineRepeatedMemory').include?('_inlineTwice')
 abort 'side-effect argument was expanded' unless calls(objdump,object,functions,'inlineEffectArgument').include?('_inlineBinding')
 abort 'builtin cast was captured by the caller' unless calls(objdump,object,functions,'inlineHygiene').include?('_inlineCastShift')
 abort 'CLZ cast was captured by the caller' unless calls(objdump,object,functions,'inlineClzHygiene').include?('_inlineClzCast')
 abort 'caller expansion budget was exceeded' unless calls(objdump,object,functions,'inlineBudget').include?('_inlineBinding')
 abort 'constant divisor retained a runtime division trap' if calls(objdump,object,functions,'inlineDivided').include?('_mehfn.divZero')
end
RUBY
export MEH_ARM64_PIPELINE=neon
for mode in ordinary debug profile undefined thread; do
	flags=()
	case $mode in
		debug) flags=(--debug-info) ;;
		profile) flags=(--profile-symbols) ;;
		undefined|thread) flags=(--sanitize="$mode") ;;
	esac
	MEH_BACKEND_OBJECT_ONLY=1 build "$fixture" "$tmp/$mode.o" ${flags[@]+"${flags[@]}"}
	ruby "$tmp/check.rb" "$objdump" "$tmp/$mode.o" "$mode"
done
# A wide unrelated call must not inflate an expanded helper's scratch frame.
ruby - "$tmp/pressure.meh" <<'RUBY_PRESSURE'
s = "fn wide(" + (0...400).map { |i| "p#{i}:int64" }.join(',') + ") int64 { ret p0 }\n"
s += "fn inlineRotate(value:uint64, amount:int64) uint64 { ret (value >> uint(amount)) | (value << uint(64-amount)) }\n"
s += "fn pressureCaller() int64 { value:uint64=123; result=inlineRotate(value,13); sum=wide(" + Array.new(400,'1').join(',') + "); println(result); ret sum-1 }\n"
s += "fn main() int64 { ret pressureCaller() }\n"
File.write(ARGV.fetch(0), s)
RUBY_PRESSURE
MEH_BACKEND_OBJECT_ONLY=1 build "$tmp/pressure.meh" "$tmp/pressure.o"
ruby "$tmp/check.rb" "$objdump" "$tmp/pressure.o" pressure

# An inlined binding must retain the callee's division-trap source location.
cat > "$tmp/binding-zero.meh" <<'MEH'
fn bindingTrap(value:int64, divisor:int64) int64
{
	result = value / divisor
	ret result + 1
}
fn main() int64 { value = int64(123); ret bindingTrap(value, 0) }
MEH
for backend in native llvm; do
	selected=''
	location="$tmp/binding-zero.meh"
	if [[ $backend == llvm ]]; then selected=llvm; location=source; fi
	MEH_BACKEND=$selected build "$tmp/binding-zero.meh" "$tmp/binding-zero-$backend"
	set +e
	"$timeout_bin" -k 5 30 perl -e 'my $p=shift; system {$p} $p; my $s=$?; exit(($s&127)?128+($s&127):$s>>8)' \
		"$tmp/binding-zero-$backend" > "$tmp/binding-zero-$backend.stdout" 2> "$tmp/binding-zero-$backend.stderr"
	status=$?
	set -e
	if [[ $status != 134 || -s $tmp/binding-zero-$backend.stdout || $(head -1 "$tmp/binding-zero-$backend.stderr") != "runtime: integer division by zero at $location:3" ]]; then
		cat "$tmp/binding-zero-$backend.stdout" "$tmp/binding-zero-$backend.stderr" >&2
		echo 'scalar helper inline: binding trap lost its source location' >&2; exit 1
	fi
done

# Re-run the same values inside a coroutine with live caller locals.
perl -pe 's/^fn main\(\)/fn runScalarValues()/' "$fixture" > "$tmp/coroutine.meh"
cat >> "$tmp/coroutine.meh" <<'MEH'
@unsafe
fn ScalarHelperWorker(done:chan[int64]) { done <- runScalarValues() }
fn main() int64
{
	done = new(chan[int64], 1)
	task = co ScalarHelperWorker(done)
	result = <-done
	wait(task); close(done); free(done)
	ret result
}
MEH
build "$tmp/coroutine.meh" "$tmp/coroutine"
for workers in 1 4; do
	MEHPROCS=$workers MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/coroutine" > "$tmp/coroutine.stdout" 2> "$tmp/coroutine.stderr"
	printf 'scalar helper inline ok\n' | cmp - "$tmp/coroutine.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/coroutine.stderr"
done
echo 'scalar helper inline: four pipelines, expansion limits, protected modes and coroutines passed'
