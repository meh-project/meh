#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
mkdir -p /tmp/meh-build
work=$(mktemp -d /tmp/meh-build/amd64-bits.XXXXXX)
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Bit artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_bits"
mkdir -p "$work/project" "$work/deny"
cp "$fixture/main.meh" "$work/project/"
ruby - "$work/project/main.meh" <<'RUBY'
operations={'Add'=>'Add','Sub'=>'Sub','Mul'=>'Mul','Div'=>'Div','Rem'=>'Rem','Shl'=>'Shl','Shr'=>'Shr','Min'=>'Min','Max'=>'Max','SatAdd'=>'AddSaturating','SatSub'=>'SubSaturating','SatMul'=>'MulSaturating'}
rows=[]
[8,16,32,64].each{|width|operations.each{|name,raw|rows << "@unsafe fn #{name}#{width}(a:uint64,b:uint64) uint64 { ret raw#{raw}#{width}(a,b) }"}}
[8,16,32,64].each{|width|%w[Add Sub Mul Div Rem Shl Shr].each{|op|rows << "@unsafe fn Check#{op}#{width}(a:uint64,b:uint64,part:uint64) uint64 { value,failed=raw#{op}Checked#{width}(a,b); if part != 0 { ret uint64(failed) }; ret value }"}}
File.open(ARGV[0],'a'){|f|f.write("\n"+rows.join("\n")+"\n")}
RUBY
cat "$fixture/crc.c" "$fixture/binary.c" "$fixture/checked.c" "$fixture/driver.c" > "$work/native-driver.c"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_BITS_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export AMD64_BITS_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target linux/amd64 --strip never --force -o "$work/bits.o"
 driver "$work/bits.o" "$work/native-driver.c"
done
test ! -s "$work/tools.log"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/reference.ll"
 printf '#define BITS_PREFIX "mehfn.bits."\n#define BITS_PRIVATE_ABI 1\n' > "$work/driver.c"; cat "$work/native-driver.c" >> "$work/driver.c"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
  driver "$work/reference.o" "$work/driver.c"
 done
fi
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ "${AMD64_BITS_ARM_CONTROL:-0}" = 1 ]; then
 case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) printf 'ARM LLVM execution control requires a Darwin ARM64 host\n' >&2; exit 1;; esac
 : "${AMD64_RAW_OPT:?explicit opt required for ARM LLVM controls}" "${AMD64_RAW_LLC:?explicit llc required for ARM LLVM controls}"
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime none --target darwin/arm64 --force -o "$work/arm.ll"
 printf '#define BITS_PREFIX "_mehfn.bits."\n#define BITS_PRIVATE_ABI 1\n' > "$work/arm-driver.c"; cat "$work/native-driver.c" >> "$work/arm-driver.c"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/arm.ll" -o "$work/arm.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -mattr=+crc -filetype=obj -relocation-model=pic "$work/arm.bc" -o "$work/arm.o"
  run "${AMD64_BITS_HOST_CC:-/usr/bin/clang}" -std=c11 -O2 -Wall -Wextra -Werror "$work/arm-driver.c" "$work/arm.o" -o "$work/arm-check"
  run "$work/arm-check"
 done
 printf 'ARM LLVM raw primitive C controls pass at O0/O2\n'
fi
if "$compiler" check "$root/tests/reject/raw_ctz_float.meh" --stdlib "$stdlib" > "$work/reject.log" 2>&1; then exit 1; fi
grep -Fq 'rawCtz64() requires an integer value' "$work/reject.log"
printf 'Native amd64 unary/binary/checked lanes and CRC: all pipelines and independent C controls pass\n'
