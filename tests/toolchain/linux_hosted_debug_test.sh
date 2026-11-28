#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}
stdlib=${2:-$root/stdlib}
target=${LINUX_DEBUG_TARGET:-linux/x86_64}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-linux-debug.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"
	else printf 'Hosted debug artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
export MEH_CACHE_DIR="$work/cache"
dump=$(sh "$root/scripts/llvm-tool.sh" llvm-dwarfdump)
symbolizer=$(sh "$root/scripts/llvm-tool.sh" llvm-symbolizer)
readelf=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf)
objcopy=$(sh "$root/scripts/llvm-tool.sh" llvm-objcopy)
ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
cd "$work"
cat > main.meh <<'MEH'
extern fn foreign_value() int32
fn mehValue() int64
{
	ret 31 + int64(foreign_value())
}
fn main() int64 { ret mehValue() }
MEH
cat > mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("local/hosted-debug")
	b = p.Binary("sample")
	b.Source("main.meh")
	b.LinkFlags("release", "-L. -lfixture")
	mehk.AddProject(p)
}
MEHK
cat > native.c <<'C'
__asm__(".pushsection .debug_meh,\"\",@progbits\n.quad debug_only_missing\n.popsection");
struct fixture_type { int first_value; int second_value; int third_value; };
int foreign_value(void)
{
	struct fixture_type debug_local_value = {13, 14, 15};
	return debug_local_value.first_value
		+ debug_local_value.second_value
		+ debug_local_value.third_value;
}
C
clang --target=x86_64-linux-gnu -g -gdwarf-4 -c native.c -o native.o
"$objcopy" --compress-debug-sections=zlib native.o compressed.o
"$readelf" -S --wide compressed.o > input-sections.txt
grep -Eq '\.debug_info.*[[:space:]]C[[:space:]]' input-sections.txt
"$ar" rcs libfixture.a compressed.o
build() {
	set -- "$@" --target "$target" --linker mld --stdlib "$stdlib" --static-runtime --static-stdlib --debug-info --verbose
	if [ -n "${LINUX_DEBUG_SYSROOT:-}" ]; then set -- "$@" --sysroot "$LINUX_DEBUG_SYSROOT"; fi
	"$compiler" build . "$@"
}
build -o sample > build.log 2>&1
grep -Fq 'mld (in-process)' build.log
if grep -Fq 'trying an external tool' build.log; then exit 1; fi
"$dump" --verify sample
"$readelf" -S -l --wide sample > image.txt
"$readelf" -x .debug_meh sample > debug-only.txt
grep -Eq '00000000 00000000' debug-only.txt
awk '{
	for (i = 1; i < NF; i++)
		if ($i == ".debug_info" && $(i+1) == "PROGBITS") found = ($(i+2) ~ /^0+$/ && $(i+6) !~ /A/)
} END { exit !found }' image.txt
check_source() {
	"$dump" --name="$1" sample > "$1.info"
	address=$(awk '/DW_AT_low_pc/ { gsub(/[()]/, "", $2); print $2; exit }' "$1.info")
	test -n "$address"
	"$symbolizer" --obj=sample "$address" > "$1.symbol"
	grep -Fq "$1" "$1.symbol"
	grep -Fq "$2" "$1.symbol"
}
check_source mehValue 'main.meh:2:'
check_source foreign_value 'native.c:'
cp sample cold
rm sample
build -o sample > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
cmp sample cold
build --strip always -o stripped > stripped.log 2>&1
"$readelf" -S --wide stripped > stripped.txt
if grep -Fq '.debug_info' stripped.txt; then exit 1; fi
if [ -n "${LINUX_DEBUG_RUNNER:-}" ]; then
	result=0
	"$LINUX_DEBUG_RUNNER" "$work/sample" || result=$?
	test "$result" = 73
fi
printf 'Hosted ELF DWARF source lookup, compressed archives and cache replay passed\n'
