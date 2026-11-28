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
