#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
clang=${5:-$(command -v clang)}

mkdir -p "$work/sdk" "$work/project"
cd "$work"
cat > definitions.c <<'C'
int implementation(void) { return 73; }
int shared_value = 17;
C
printf 'int cppImplementation() { return 73; }\n' > native.cpp
"$clang" --target=x86_64-pc-windows-msvc -c definitions.c -o definitions.obj
"$clang" --target=x86_64-pc-windows-msvc -c native.cpp -o native.obj
"$ar" rcs definitions.lib definitions.obj native.obj

for mode in bom editandcontinue unknown; do
	{
		printf '.section .drectve,"yn"\n'
		if [ "$mode" = bom ]; then printf '.byte 0xef, 0xbb, 0xbf\n'; fi
		if [ "$mode" != bom ]; then printf '.ascii " /EDITANDCONTINUE"\n'; fi
		if [ "$mode" = unknown ]; then printf '.ascii " /ThrowingNew /UNKNOWN_DIRECTIVE:value"\n'; fi
		printf '.ascii " /EXPORT:Fixture=implementation"\n'
	} > "$mode.s"
	"$clang" --target=x86_64-pc-windows-msvc -c "$mode.s" -o "$mode.obj"
done
for mode in bom editandcontinue; do
	"$mld" --pe --dll -o "$mode.dll" definitions.obj "$mode.obj"
	"$readobj" --coff-exports "$mode.dll" > "$mode.txt"
	grep -Fq 'Name: Fixture' "$mode.txt"
done
if "$mld" --pe --dll -o unknown.dll definitions.obj unknown.obj > unknown.log 2>&1; then exit 1; fi
grep -Fq 'unsupported linker directive: UNKNOWN_DIRECTIVE' unknown.log

mkdir allocator-objects
cat > allocator-objects/allocator.c <<'C'
#pragma comment(linker, "/ThrowingNew")
int vendor_allocate(void) { return 73; }
C
printf '.section .drectve,"yn"\n.ascii " /EXPORT:Allocation=vendor_allocate"\n' > allocator-objects/export.s
"$clang" --target=x86_64-pc-windows-msvc -c allocator-objects/allocator.c -o allocator-objects/allocator.obj
"$clang" --target=x86_64-pc-windows-msvc -c allocator-objects/export.s -o allocator-objects/export.obj
"$ar" rcs allocator.lib allocator-objects/allocator.obj
"$mld" --pe --dll -o allocation.dll allocator-objects/export.obj allocator.lib
"$readobj" --coff-exports allocation.dll > allocation.txt
grep -Fq 'Name: Allocation' allocation.txt

mkdir sanitizer-hint
(
	cd sanitizer-hint
	cat > provider.c <<'C'
#pragma comment(linker, SANITIZER_HINT)
__declspec(dllexport) int provider(void) { return 73; }
C
	for hint in INFERASANLIBS INFERASANLIBS:nO INFERASANLIBS:YES; do
		"$clang" --target=x86_64-pc-windows-msvc "-DSANITIZER_HINT=\"/$hint\"" -c provider.c -o provider.obj
		if [ "$hint" = INFERASANLIBS:YES ]; then
			if "$mld" --pe --dll -o invalid.dll provider.obj > invalid.log 2>&1; then exit 1; fi
			grep -Fq 'unsupported linker directive: INFERASANLIBS' invalid.log
			continue
		fi
		output=enabled.dll
		if [ "$hint" = INFERASANLIBS:nO ]; then output=disabled.dll; fi
		"$mld" --pe --dll -o "$output" provider.obj
		"$readobj" --coff-exports "$output" | grep -Fxq '  Name: provider'
	done
	"$clang" --target=x86_64-pc-windows-msvc -fsanitize=address '-DSANITIZER_HINT="/INFERASANLIBS"' \
		-c provider.c -o instrumented.obj
	if "$mld" --pe --dll -o invalid.dll instrumented.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'undefined or discarded symbol __asan_init' invalid.log
)

cat > visibility.c <<'C'
__attribute__((visibility("hidden"))) int vendor_internal(void) { return 73; }
__declspec(dllexport) int vendor_public(void) { return vendor_internal(); }
C
"$clang" --target=x86_64-w64-windows-gnu -O2 -c visibility.c -o visibility.obj
"$readobj" --coff-directives visibility.obj | grep -Fq -- '-exclude-symbols:vendor_internal'
"$mld" --pe --dll -o visibility.dll visibility.obj
"$readobj" --coff-exports visibility.dll > visibility.txt
grep -Fq 'Name: vendor_public' visibility.txt
if grep -Fq 'Name: vendor_internal' visibility.txt; then exit 1; fi
"$mld" --pe --dll --export vendor_internal -o visibility-explicit.dll visibility.obj
"$readobj" --coff-exports visibility-explicit.dll > visibility-explicit.txt
grep -Fq 'Name: vendor_public' visibility-explicit.txt
grep -Fq 'Name: vendor_internal' visibility-explicit.txt

mkdir auto-exports
cat > auto-exports/vendor.c <<'C'
int library_shared = 73;
int library_zero;
int archive_used(void);
int runtime_helper(void);
__attribute__((visibility("hidden"))) int library_private(void) { return 2; }
int library_value(void) { return library_shared + library_zero + archive_used() + runtime_helper(); }
int DllMain(void *module, unsigned reason, void *reserved) { return 1; }
C
cat > auto-exports/folds.c <<'C'
int library_fold_a(void) { return 2; }
int library_fold_b(void) { return 2; }
C
cat > auto-exports/consumer.c <<'C'
__declspec(dllimport) extern int library_shared;
__declspec(dllimport) extern int library_zero;
__declspec(dllimport) int library_value(void);
__declspec(dllexport) int use_library(void) { return library_shared + library_zero + library_value(); }
C
printf 'int archive_used(void) { return 1; }\n' > auto-exports/used.c
printf 'int archive_unused(void) { return 1; }\n' > auto-exports/unused.c
printf 'int runtime_helper(void) { return 1; }\n' > auto-exports/runtime.c
"$clang" --target=x86_64-w64-windows-gnu -O2 -ffunction-sections -fcommon -c auto-exports/vendor.c -o auto-exports/vendor.obj
"$clang" --target=x86_64-pc-windows-msvc -O2 -ffunction-sections -c auto-exports/folds.c -o auto-exports/folds.obj
for part in used unused runtime consumer; do
	"$clang" --target=x86_64-w64-windows-gnu -c "auto-exports/$part.c" -o "auto-exports/$part.obj"
done
"$ar" rcs auto-exports/libvendor.a auto-exports/used.obj auto-exports/unused.obj
"$ar" rcs auto-exports/libmingwex.a auto-exports/runtime.obj
"$readobj" --coff-directives auto-exports/vendor.obj | grep -Fq -- '-exclude-symbols:library_private'
(
	cd auto-exports
	"$mld" --pe --dll --export-all-symbols -o auto.dll vendor.obj folds.obj libvendor.a libmingwex.a
	"$mld" --pe --dll --export library_private -o explicit.dll vendor.obj folds.obj libvendor.a libmingwex.a
	"$mld" --pe --dll --export-all-symbols --export library_private --opt NOICF -o combined.dll vendor.obj folds.obj libvendor.a libmingwex.a
	"$mld" --pe --dll --export-all-symbols --whole-archive-library libmingwex.a -o whole.dll vendor.obj folds.obj libvendor.a
	for variant in auto explicit combined whole; do
		"$readobj" --coff-exports "$variant.dll" > "$variant.txt"
	done
	awk '/Name:/ {print $2}' auto.txt > names.txt
	printf '%s\n' archive_used library_fold_a library_fold_b library_shared library_value library_zero > expected.txt
	cmp names.txt expected.txt
	awk '/Name:/ {print $2}' explicit.txt | grep -Fxq library_private
	test "$(grep -c 'Name:' explicit.txt)" -eq 1
	grep -Fq 'Name: library_private' combined.txt
	test "$(grep -c 'Name:' combined.txt)" -eq 7
	grep -Fq 'Name: runtime_helper' whole.txt
	for variant in auto combined; do
		first=$(awk '/Name: library_fold_a$/ {getline; print $2}' "$variant.txt")
		second=$(awk '/Name: library_fold_b$/ {getline; print $2}' "$variant.txt")
		if [ "$variant" = auto ]; then test "$first" = "$second"; else test "$first" != "$second"; fi
	done
	"$readobj" --file-headers auto.lib > imports.txt
	"$mld" --pe --dll -o consumer.dll consumer.obj auto.lib
	"$readobj" --coff-imports consumer.dll > consumer.txt
	grep -Fq 'Name: auto.dll' consumer.txt
	for entry in library_shared library_zero library_value; do
		kind=data
		if [ "$entry" = library_value ]; then kind=code; fi
		awk -v entry="$entry" -v kind="$kind" '/^Type:/ {type=$2}
			/^Export name:/ && $3 == entry && type == kind {found=1}
			END {exit !found}' imports.txt
		grep -Fq "Symbol: $entry " consumer.txt
	done
)

mkdir ordinal-objects
cat > ordinal-objects/exports.c <<'C'
__declspec(dllexport) int named(void) { return 73; }
__declspec(dllexport) int ordinal_only(void) { return 74; }
__declspec(dllexport) int shared_ordinal = 75;
C
cat > ordinal-objects/exports.def <<'DEF'
LIBRARY ordinals
EXPORTS
	named @17
	ordinal_only @18 NONAME
	shared_ordinal @19
DEF
"$clang" --target=x86_64-pc-windows-msvc -c ordinal-objects/exports.c -o ordinal-objects/exports.obj
"$mld" --pe --dll --def ordinal-objects/exports.def -o ordinals.dll ordinal-objects/exports.obj
"$readobj" --coff-exports ordinals.dll > ordinals.txt
awk '/Ordinal: 17$/{getline; if ($0 ~ /Name: named$/) found=1} END{exit !found}' ordinals.txt
awk '/Ordinal: 18$/{getline; if ($0 ~ /Name: *$/) found=1} END{exit !found}' ordinals.txt
awk '/Ordinal: 19$/{getline; if ($0 ~ /Name: shared_ordinal$/) found=1} END{exit !found}' ordinals.txt
"$readobj" --file-headers ordinals.lib > ordinal-imports.txt
grep -Fq 'Type: data' ordinal-imports.txt
grep -Fq 'Symbol: __imp_shared_ordinal' ordinal-imports.txt
if "$mld" --pe --dll --export named,@20 --def ordinal-objects/exports.def -o conflict.dll \
	ordinal-objects/exports.obj > conflict.log 2>&1; then exit 1; fi
grep -Fq 'conflicting or duplicate export: named' conflict.log
printf '.section .drectve,"yn"\n.ascii " /EXPORT:named,@17"\n' > ordinal-objects/conflict.s
"$clang" --target=x86_64-pc-windows-msvc -c ordinal-objects/conflict.s -o ordinal-objects/conflict.obj
if "$mld" --pe --dll --def ordinal-objects/exports.def -o conflict.dll ordinal-objects/exports.obj \
	ordinal-objects/conflict.obj > conflict.log 2>&1; then exit 1; fi
grep -Fq 'conflicting or duplicate export: named' conflict.log

mkdir import-mapping
(
	cd import-mapping
	cat > provider.c <<'C'
int implementation(void) { return 4; }
int native_entry(void) { return 7; }
int preferred(void) { return 73; }
C
	cat > consumer.c <<'C'
__declspec(dllimport) int compatibility(void);
__declspec(dllimport) int native_entry(void);
__declspec(dllimport) int ordinal_alias(void);
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void)
{
	ExitProcess(compatibility() == 73 && native_entry() == 73 && ordinal_alias() == 4 ? 73 : 1);
}
C
	cat > mapped.def <<'DEF'
LIBRARY mapped.dll
EXPORTS
	compatibility=implementation == preferred
	native_entry==preferred
	ordinal_alias=implementation @17 NONAME == preferred
	preferred
DEF
	for source in provider consumer; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$source.c" -o "$source.obj"
	done
	"$mld" --pe --dll --def mapped.def -o mapped.dll provider.obj
	"$readobj" --coff-exports mapped.dll > exports.txt
	for name in compatibility native_entry preferred; do grep -Fq "Name: $name" exports.txt; done
	if grep -Fq 'Name: ordinal_alias' exports.txt; then exit 1; fi
	"$readobj" --file-headers mapped.lib > library.txt
	test "$(grep -Fc 'Name type: export as' library.txt)" -eq 2
	for name in compatibility native_entry; do
		grep -Fxq "Symbol: __imp_$name" library.txt
	done
	printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
	"$(dirname "$readobj")/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
	"$mld" --pe --entry entry -o client.exe consumer.obj mapped.lib kernel.lib
	"$readobj" --coff-imports client.exe > imports.txt
	grep -Fq 'Symbol: preferred ' imports.txt
	grep -Eq 'Symbol: +\(17\)' imports.txt
	if grep -Eq 'Symbol: (compatibility|native_entry) ' imports.txt; then exit 1; fi
	for spec in 'native_entry ==' 'native_entry == = preferred' 'native_entry == preferred == second' 'native_entry = == preferred'; do
		printf 'EXPORTS\n %s\n' "$spec" > invalid.def
		if "$mld" --pe --dll --def invalid.def -o invalid.dll provider.obj > invalid.log 2>&1; then exit 1; fi
		grep -Eq 'missing export import name|duplicate export import name|missing export target' invalid.log
		test ! -e invalid.dll
	done
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/client.exe" || result=$?
		test "$result" -eq 73
	fi
)

mkdir export-as
(
	cd export-as
	cat > provider.c <<'C'
#ifdef DIRECTIVES
#pragma comment(linker, "/EXPORT:local=implementation,ExPoRtAs,public_name")
#pragma comment(linker, "/EXPORT:ordinal_local=implementation,@17,NONAME,EXPORTAS,ordinal_public")
#endif
int implementation(void) { return 73; }
C
	cat > consumer.c <<'C'
__declspec(dllimport) int local(void);
__declspec(dllimport) int ordinal_local(void);
__declspec(dllimport) void ExitProcess(unsigned);
void entry(void) { ExitProcess(local() == 73 && ordinal_local() == 73 ? 73 : 1); }
C
	cat > aliases.def <<'DEF'
EXPORTS
	local=implementation == ignored EXPORTAS public_name
	ordinal_local=implementation @17 NONAME EXPORTAS ordinal_public
DEF
	for source in provider consumer; do
		"$clang" --target=x86_64-pc-windows-msvc -c "$source.c" -o "$source.obj"
	done
	"$clang" --target=x86_64-pc-windows-msvc -DDIRECTIVES -c provider.c -o directives.obj
	for mode in definition directive; do
		mkdir "$mode"
		(
			cd "$mode"
			if [ "$mode" = definition ]; then set -- --def ../aliases.def ../provider.obj; else set -- ../directives.obj; fi
			"$mld" --pe --dll -o aliases.dll "$@"
			"$readobj" --coff-exports aliases.dll > exports.txt
			grep -Fxq '  Name: public_name' exports.txt
			if grep -Eq 'Name: (local|implementation|ordinal_public|ordinal_local|ignored)$' exports.txt; then exit 1; fi
			"$readobj" --file-headers aliases.lib > library.txt
			grep -Fxq 'Name type: export as' library.txt
			grep -Fxq 'Export name: public_name' library.txt
			grep -Fxq 'Name type: ordinal' library.txt
			for symbol in local __imp_local ordinal_local __imp_ordinal_local; do
				grep -Fxq "Symbol: $symbol" library.txt
			done
			"$mld" --pe --entry entry -o client.exe ../consumer.obj aliases.lib ../../import-mapping/kernel.lib
			"$readobj" --coff-imports client.exe > imports.txt
			grep -Fq 'Symbol: public_name ' imports.txt
			grep -Eq 'Symbol: +\(17\)' imports.txt
			if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
				result=0
				"$WINDOWS_AMD64_RUNNER" "$PWD/client.exe" || result=$?
				test "$result" -eq 73
			fi
		)
	done
	for spec in 'local=implementation EXPORTAS' 'local=implementation EXPORTAS public_name @17'; do
		printf 'EXPORTS\n %s\n' "$spec" > invalid.def
		if "$mld" --pe --dll --def invalid.def -o invalid.dll provider.obj > invalid.log 2>&1; then exit 1; fi
		grep -Fq 'EXPORTAS requires a final export name' invalid.log
	done
	if "$mld" --pe --dll --export 'local=implementation,EXPORTAS,public_name,@17' \
		-o invalid.dll provider.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'EXPORTAS requires a final export name' invalid.log
	if "$mld" --pe --dll --export 'duplicate=implementation,EXPORTAS,public_name' --def aliases.def \
		-o invalid.dll provider.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'conflicting or duplicate export: public_name' invalid.log
	cat > invalid.def <<'DEF'
EXPORTS
	local=implementation EXPORTAS first_public
	local=implementation EXPORTAS second_public
DEF
	if "$mld" --pe --dll --def invalid.def -o invalid.dll provider.obj > invalid.log 2>&1; then exit 1; fi
	grep -Fq 'conflicting import library symbol: local' invalid.log
	test ! -e invalid.dll
)

mkdir constant-import
(
	cd constant-import
	cat > provider.c <<'C'
#ifdef DIRECTIVES
#pragma comment(linker, "/EXPORT:stable,constant")
#pragma comment(linker, "/EXPORT:regular,DATA")
#endif
const int stable = 73;
const int regular = 4;
C
	cat > bare.c <<'C'
#ifndef NAME
#define NAME stable
#endif
extern const int *NAME;
int bare_value(void) { return *NAME; }
C
	cat > consumer.c <<'C'
__declspec(dllimport) extern const int stable;
__declspec(dllimport) extern const int regular;
__declspec(dllimport) void ExitProcess(unsigned);
int bare_value(void);
void entry(void) { ExitProcess(stable == 73 && bare_value() == 73 && regular == 4 ? 73 : 1); }
C
	printf 'LIBRARY vendor.dll\nEXPORTS\n stable CONSTANT\n regular DATA\n' > vendor.def
	for source in provider bare consumer; do
		"$clang" --target=x86_64-pc-windows-msvc -O2 -c "$source.c" -o "$source.obj"
	done
	"$clang" --target=x86_64-pc-windows-msvc -O2 -DDIRECTIVES -c provider.c -o directives.obj
	"$clang" --target=x86_64-pc-windows-msvc -O2 -DNAME=regular -c bare.c -o bare-data.obj
	"$mld" --pe --dll --def vendor.def -o vendor.dll provider.obj
	"$mld" --pe --dll --implib directives.lib -o directives.dll directives.obj
	sed 's/stable CONSTANT/stable DATA CONSTANT/' vendor.def > data-first.def
	sed 's/stable CONSTANT/stable CONSTANT DATA/' vendor.def > const-first.def
	for order in data-first const-first; do
		"$mld" --pe --dll --def "$order.def" -o "$order.dll" provider.obj
	done
	for library in vendor.lib directives.lib data-first.lib const-first.lib; do
		"$readobj" --file-headers "$library" > library.txt
		grep -Fxq 'Type: const' library.txt
		grep -Fxq 'Type: data' library.txt
		grep -Fxq 'Symbol: stable' library.txt
		grep -Fxq 'Symbol: __imp_stable' library.txt
		grep -Fxq 'Symbol: __imp_regular' library.txt
		if grep -Fxq 'Symbol: regular' library.txt; then exit 1; fi
	done
	"$(dirname "$readobj")/llvm-nm" --print-armap vendor.lib > archive.txt
	for symbol in stable __imp_stable __imp_regular; do
		grep -Fxq "$symbol in vendor.dll" archive.txt
	done
	if grep -Fxq 'regular in vendor.dll' archive.txt; then exit 1; fi
	"$mld" --pe --dll --export bare_value -o bare-only.dll bare.obj vendor.lib
	"$readobj" --coff-imports bare-only.dll > bare-only.txt
	test "$(grep -Fc 'Symbol: stable ' bare-only.txt)" -eq 1
	"$mld" --pe --entry entry -o client.exe bare.obj consumer.obj vendor.lib ../import-mapping/kernel.lib
	"$readobj" --coff-imports client.exe > imports.txt
	test "$(grep -Fc 'Symbol: stable ' imports.txt)" -eq 1
	test "$(grep -Fc 'Symbol: regular ' imports.txt)" -eq 1
	if "$mld" --pe --entry entry -o invalid.exe bare-data.obj consumer.obj vendor.lib ../import-mapping/kernel.lib > data.log 2>&1; then exit 1; fi
	grep -Fq 'undefined or discarded symbol regular' data.log
	if "$mld" --pe --entry entry --delay-load vendor.dll -o invalid.exe bare.obj consumer.obj vendor.lib ../import-mapping/kernel.lib > delay.log 2>&1; then exit 1; fi
	grep -Fq 'cannot delay-load data import' delay.log
	sed 's/CONSTANT/constant/' vendor.def > wrong-case.def
	if "$mld" --pe --dll --def wrong-case.def -o invalid.dll provider.obj > case.log 2>&1; then exit 1; fi
	grep -Fq 'invalid or repeated export attribute: constant' case.log
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/client.exe" || result=$?
		test "$result" -eq 73
	fi
)

cat > exports.def <<'DEF'
; The import name is independent of the output filename.
LIBRARY "api x00 contract"
EXPORTS DefOrdinal = ?cppImplementation@@YAHXZ @ 7 NONAME
	Shared = shared_value DATA
	Forward = KERNEL32.GetCurrentProcessId @9
EXPORTS
	Hidden = implementation @10 PRIVATE
	"DATA" = implementation @11
	Name_x00 = implementation @12
DEF
{ printf '\357\273\277'; awk '{ printf "%s\r\n", $0 }' exports.def; } > exports.txt
"$mld" --pe --dll --def exports.txt --implib api.lib -o standalone.dll definitions.lib
"$readobj" --coff-exports standalone.dll > standalone.txt
grep -Fq 'Ordinal: 7' standalone.txt
grep -Fq 'Name: Hidden' standalone.txt
grep -Fq 'Name: DATA' standalone.txt
grep -Fq 'Name: Name_x00' standalone.txt
grep -Fq 'ForwardedTo: KERNEL32.GetCurrentProcessId' standalone.txt
if grep -Fq 'Name: DefOrdinal' standalone.txt; then exit 1; fi
"$readobj" --file-headers api.lib > imports.txt
grep -Fq 'File: api x00 contract.dll' imports.txt
grep -Fq 'Name type: ordinal' imports.txt
grep -Fq 'Symbol: __imp_Shared' imports.txt
if grep -Eq 'Symbol: (__imp_)?Hidden$' imports.txt; then exit 1; fi

cp exports.def definitions.obj native.obj project/
cat > project/main.meh <<'MEH'
fn Keep_x00() int64 { ret 1 }
MEH
cat > project/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/definition")
	dll = p.SharedLibrary("compiled")
	dll.Source("main.meh")
	dll.LinkFlags("release", "exports.def definitions.obj native.obj")
	mehk.AddProject(p)
}
MEHK
build_project() (
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "$work/project/compiled.dll"
)
build_project
"$readobj" --coff-exports project/compiled.dll > compiled.txt
grep -Fq 'Name: Hidden' compiled.txt
grep -Fq 'Name: compiled.Keep_x00' compiled.txt
for suffix in dll lib h; do mv "project/compiled.$suffix" "original.$suffix"; done
build_project > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
for suffix in dll lib h; do cmp "project/compiled.$suffix" "original.$suffix"; done

cp "$root/tests/toolchain/fixtures/windows_definition/client.c" client.c
cat > main.meh <<'MEH'
@link windows api
@impl c verify_definition "client.c"
extern fn verify_definition() int32
fn main() int64 { ret int64(verify_definition()) }
MEH
"$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none \
	--cc "$clang" --sysroot "$work/sdk" -o probe.exe
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for dll in standalone.dll project/compiled.dll; do
		cp "$dll" "api x00 contract.dll"
		result=0
		"$WINDOWS_AMD64_RUNNER" "$work/probe.exe" || result=$?
		if [ "$result" -ne 73 ]; then
			printf 'DLL definition fixture %s returned %s (expected 73)\n' "$dll" "$result" >&2
			exit 1
		fi
	done
fi

sed 's/@9$/@14/' project/exports.def > project/revised.def
mv project/revised.def project/exports.def
build_project > changed.log 2>&1
if grep -Fq 'up to date (cached)' changed.log; then exit 1; fi
"$readobj" --coff-exports project/compiled.dll > changed.txt
awk '/Ordinal: 14/{getline; if ($0 ~ /Name: Forward/) found=1} END{exit !found}' changed.txt

printf 'EXPORTS\n  Broken=implementation NONAME\n' > malformed.def
if "$mld" --pe --dll -o malformed.dll definitions.obj malformed.def > malformed.log 2>&1; then exit 1; fi
grep -Fq 'malformed.def:2: NONAME requires an explicit export ordinal' malformed.log
test ! -e malformed.dll
