#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")

mkdir -p "$work"
cd "$work"
cat > dependency.c <<'C'
__declspec(dllexport) int optional_service(void) { return 73; }
C
cat > provider.c <<'C'
__declspec(dllimport) int optional_service(void);
static __declspec(noinline) int transitive(void) { return optional_service(); }
int dormant(void) { return transitive(); }
static __declspec(noinline) int retained(void) { return 73; }
__declspec(dllexport) int live(void) { return retained(); }
C
for source in dependency provider; do
	"$clang" --target=x86_64-pc-windows-msvc -gdwarf -ffunction-sections -c "$source.c" -o "$source.obj"
done
"$mld" --pe --dll -o optional.dll dependency.obj
mkdir default disabled forced msvc
"$mld" --pe --dll --profile-symbols -o default/choice.dll provider.obj optional.lib
"$mld" --pe --dll --profile-symbols --opt NOREF -o disabled/choice.dll provider.obj optional.lib
"$mld" --pe --dll --profile-symbols --include dormant -o forced/choice.dll provider.obj optional.lib
for mode in default disabled forced; do
	"$readobj" --coff-imports --symbols --unwind "$mode/choice.dll" > "$mode/image.txt"
	grep -Fq 'Name: retained' "$mode/image.txt"
	"$llvm_bin/llvm-dwarfdump" --verify "$mode/choice.dll"
done
if grep -Eq 'optional.dll|Name: (dormant|transitive)$' default/image.txt; then exit 1; fi
if "$mld" --pe --dll -o missing.dll provider.obj > missing.log 2>&1; then exit 1; fi
grep -Fq 'undefined symbol __imp_optional_service' missing.log
for mode in disabled forced; do
	grep -Fq 'Name: optional.dll' "$mode/image.txt"
	grep -Fq 'Name: transitive' "$mode/image.txt"
	test "$(grep -c 'RuntimeFunction {' "$mode/image.txt")" -gt "$(grep -c 'RuntimeFunction {' default/image.txt)"
done

cat > msvc/main.meh <<'MEH'
extern fn live() int32
fn main() int64 { ret int64(live()) }
MEH
for mode in REF NOREF DEBUG; do
	opt="/OPT:$mode,NOICF"
	set --
	if [ "$mode" = DEBUG ]; then
		opt=''
		set -- --debug-info
	fi
	cat > msvc/mehkfile <<MEHK
@inc mehk
fn targets()
{
	p = mehk.Project("win/references")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "../provider.obj ../optional.lib $opt")
	mehk.AddProject(p)
}
MEHK
	(cd msvc && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none "$@" -o "$mode.exe")
	"$readobj" --coff-imports "msvc/$mode.exe" > "msvc/$mode.txt"
done
if grep -Fq 'Name: optional.dll' msvc/REF.txt; then exit 1; fi
grep -Fq 'Name: optional.dll' msvc/NOREF.txt
grep -Fq 'Name: optional.dll' msvc/DEBUG.txt
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	status=0
	"$WINDOWS_AMD64_RUNNER" "$work/msvc/REF.exe" || status=$?
	test "$status" -eq 73
	cp optional.dll msvc/
	status=0
	"$WINDOWS_AMD64_RUNNER" "$work/msvc/NOREF.exe" || status=$?
	test "$status" -eq 73
fi
