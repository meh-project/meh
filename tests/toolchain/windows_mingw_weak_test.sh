#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=${5:-$(command -v clang)}
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
llvm_bin=$(dirname "$readobj")
target=x86_64-w64-windows-gnu

mkdir -p "$work"
cd "$work"
for name in first second; do
	cat > "$name.c" <<C
extern int optional(void) __attribute__((weak));
__declspec(dllexport) int $name(void) { return optional ? optional() : 73; }
C
	"$clang" --target="$target" -c "$name.c" -o "$name.obj"
	"$readobj" --symbols "$name.obj" > "$name.txt"
	grep -Fq "Linked: .weak.optional.default.$name " "$name.txt"
done
for body in a b; do
	value=91
	if [ "$body" = b ]; then value=92; fi
	cat > "body-$body.c" <<C
__attribute__((weak)) int optional(void) { return $value; }
__declspec(dllexport) int provider_$body(void) { return 73; }
C
	"$clang" --target="$target" -c "body-$body.c" -o "body-$body.obj"
done
printf 'int optional(void) { return 99; }\n' > strong.c
"$clang" --target="$target" -c strong.c -o strong.obj
"$llvm_bin/llvm-ar" rcs body.lib body-a.obj

for pair in absent:73 before:91 after:91 two-bodies:91 archive:91 strong:99; do
	mode=${pair%:*}
	value=${pair#*:}
	mkdir "$mode"
	case "$mode" in
		absent) set -- first.obj second.obj ;;
		before) set -- body-a.obj first.obj second.obj ;;
		after) set -- first.obj second.obj body-a.obj ;;
		two-bodies) set -- second.obj body-a.obj body-b.obj first.obj ;;
		archive) set -- first.obj second.obj body.lib --include provider_a ;;
		strong) set -- first.obj second.obj body-a.obj strong.obj ;;
	esac
	"$mld" --pe --dll -o "$mode/weak.dll" "$@"
	cat > "$mode/main.meh" <<MEH
@link windows weak
extern fn first() int32
extern fn second() int32
fn main() int64
{
	if first() == $value and second() == $value { ret 73 }
	ret 1
}
MEH
	(cd "$mode" && "$compiler" build main.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe)
	if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
		result=0
		"$WINDOWS_AMD64_RUNNER" "$PWD/$mode/client.exe" || result=$?
		test "$result" -eq 73
	fi
done

mkdir direct
sed '/^@link /d' after/main.meh > direct/main.meh
cat > direct/mehkfile <<'MEHK'
@inc mehk
fn targets()
{
	p = mehk.Project("win/mingw-weak")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "../first.obj ../second.obj ../body-a.obj")
	mehk.AddProject(p)
}
MEHK
(cd direct && "$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o probe.exe)
if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	result=0
	"$WINDOWS_AMD64_RUNNER" "$PWD/direct/probe.exe" || result=$?
	test "$result" -eq 73
fi

cat > system-fallback.c <<'C'
__attribute__((weak)) unsigned long GetCurrentProcessId(void) { return 73; }
__declspec(dllexport) unsigned long weak_value(void) { return GetCurrentProcessId(); }
C
cat > system-null.c <<'C'
extern unsigned long GetCurrentProcessId(void) __attribute__((weak));
__declspec(dllexport) unsigned long weak_value(void)
{ return GetCurrentProcessId ? GetCurrentProcessId() : 73; }
C
cat > system-regular.c <<'C'
extern unsigned long GetCurrentProcessId(void);
__declspec(dllexport) unsigned long regular_value(void) { return GetCurrentProcessId(); }
C
cat > system-import.c <<'C'
__declspec(dllimport) unsigned long GetCurrentProcessId(void);
__declspec(dllexport) unsigned long imported_value(void) { return GetCurrentProcessId(); }
C
for part in fallback null regular import; do
	"$clang" --target="$target" -O2 -c "system-$part.c" -o "system-$part.obj"
done
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n GetCurrentProcessId\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib
for mode in fallback null regular paired import; do
	mkdir "system-$mode"
	declarations='extern fn weak_value() uint32'
	check='weak_value() == 73'
	case "$mode" in
		fallback|null) flags="../system-$mode.obj" ;;
		regular)
			flags='../system-regular.obj'
			declarations='extern fn regular_value() uint32'
			check='regular_value() != 0' ;;
		paired)
			flags='../system-fallback.obj ../system-regular.obj'
			declarations=$(printf '%s\n' "$declarations" 'extern fn regular_value() uint32')
			check='weak_value() == 73 and regular_value() == 73' ;;
		import)
			flags='../system-fallback.obj ../system-import.obj ../kernel.lib'
			declarations=$(printf '%s\n' "$declarations" 'extern fn imported_value() uint32')
			check='imported_value() != 0 and weak_value() == imported_value()' ;;
	esac
	(
		cd "system-$mode"
		printf 'fn Keep() int64 { ret 1 }\n' > provider.meh
		cat > mehkfile <<MEHK
@inc mehk
fn targets()
{
	p = mehk.Project("win/weak-system")
	dll = p.SharedLibrary("provider")
	dll.Source("provider.meh")
	dll.LinkFlags("release", "$flags")
	mehk.AddProject(p)
}
MEHK
		"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o provider.dll
		"$readobj" --coff-imports provider.dll > imports.txt
		case "$mode" in
			regular|import) grep -Fq 'Symbol: GetCurrentProcessId ' imports.txt ;;
			*) if grep -Fq 'Symbol: GetCurrentProcessId ' imports.txt; then exit 1; fi ;;
		esac
		cat > client.meh <<MEH
@link windows provider
$declarations
fn main() int64
{
	if $check { ret 73 }
	ret 1
}
MEH
		"$compiler" build client.meh --stdlib "$stdlib" --target windows/amd64 --runtime none -o client.exe
		if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
			result=0
			"$WINDOWS_AMD64_RUNNER" "$PWD/client.exe" || result=$?
			test "$result" -eq 73
		fi
	)
done
