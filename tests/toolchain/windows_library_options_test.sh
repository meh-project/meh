#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
llvm_bin=$(dirname "$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)")

mkdir -p "$work/project" "$work/sdk path" "$work/env"
cd "$work"
export LIB="$work/env"
cat > caller.c <<'C'
#pragma comment(lib, "fallback")
void ExitProcess(unsigned);
int value(void);
void entry(void) { ExitProcess(value()); }
C
"$clang" --target=x86_64-pc-windows-msvc -c caller.c -o caller.obj
make_library() {
	printf 'int %s(void) { return %s; }\n' "${3:-value}" "$2" > provider.c
	"$clang" --target=x86_64-pc-windows-msvc -c provider.c -o provider.obj
	"$llvm_bin/llvm-ar" rcs "$1" provider.obj
}
make_library 'sdk path/chosen.lib' 73
make_library 'sdk path/fallback.lib' 74
make_library explicit.lib 75
make_library env/chosen.lib 76
make_library alternate.lib 77 backup_value
cat > plugin.c <<'C'
const char RegisterPlugin[] = "Meh Windows plugin registration";
C
cat > unused.c <<'C'
int missing_dependency(void);
int unrelated(void) { return missing_dependency(); }
C
"$clang" --target=x86_64-pc-windows-msvc -c plugin.c -o plugin.obj
"$clang" --target=x86_64-pc-windows-msvc -c unused.c -o unused.obj
"$llvm_bin/llvm-ar" rcs 'sdk path/plugin.lib' plugin.obj unused.obj
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

link() {
	"$mld" --pe --entry entry -L 'sdk path' caller.obj kernel.lib "$@"
}
link --default-library chosen -o default.exe
link --default-library chosen --exclude-default-library Chosen.LIB -o excluded.exe
cat > disallow.c <<'C'
#pragma comment(linker, "/DiSaLlOwLiB:chosen.lib")
#pragma comment(lib, "chosen")
#pragma comment(lib, "fallback")
void ExitProcess(unsigned);
int value(void);
void entry(void) { ExitProcess(value()); }
C
"$clang" --target=x86_64-pc-windows-msvc -c disallow.c -o disallow.obj
"$llvm_bin/llvm-readobj" --coff-directives disallow.obj | grep -Fiq '/disallowlib:chosen.lib'
"$mld" --pe --entry entry -L 'sdk path' -o disallow.exe disallow.obj kernel.lib
"$mld" --pe --entry entry -L 'sdk path' -o disallow-explicit.exe disallow.obj kernel.lib 'sdk path/chosen.lib'
link --default-library chosen explicit.lib -o precedence.exe
link --no-default-libraries --default-library missing explicit.lib -o explicit.exe
if link --no-default-libraries --default-library chosen -o unresolved.exe > unresolved.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol value' unresolved.log
link --default-library plugin -o no-registration.exe
link --default-library plugin --include RegisterPlugin -o registered.exe
if grep -aqF 'Meh Windows plugin registration' no-registration.exe; then exit 1; fi
grep -aqF 'Meh Windows plugin registration' registered.exe
if link --default-library plugin --include registerPlugin -o bad-symbol.exe > bad-symbol.log 2>&1; then exit 1; fi
grep -Fq 'undefined included symbol: registerPlugin' bad-symbol.log
link --no-default-libraries --alternate-name value=redirect --alternate-name redirect=backup_value alternate.lib -o alternate.exe
link --no-default-libraries --alternate-name value=backup_value explicit.lib alternate.lib -o strong.exe
if link --alternate-name value= -o malformed-alternate.exe > malformed-alternate.log 2>&1; then exit 1; fi
grep -Fq 'invalid ALTERNATENAME directive' malformed-alternate.log
printf '#pragma comment(linker, "/alternatename:value=other")\n' > conflict.c
"$clang" --target=x86_64-pc-windows-msvc -c conflict.c -o conflict.obj
if link --alternate-name value=backup_value conflict.obj -o conflict.exe > conflict.log 2>&1; then exit 1; fi
grep -Fq 'conflicting alternates for value' conflict.log

printf 'fn main() int64 { ret 0 }\n' > project/main.meh
project() {
	cat > project/mehkfile <<MEHK
@inc mehk
fn targets()
{
	p = mehk.Project("win/library-options")
	app = p.Binary("app")
	app.Source("main.meh")
	app.LinkFlags("release", "/ENTRY:entry ../${2:-caller}.obj \"/LIBPATH:../sdk path\" $1")
	mehk.AddProject(p)
}
MEHK
}
build_project() (
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o "../$1.exe"
)
project '/DEFAULTLIB:chosen'
build_project project-default
build_project project-default > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
cp project-default.exe project-saved.exe
cp env/chosen.lib 'sdk path/chosen.lib'
build_project project-default > replaced.log 2>&1
if grep -Fq 'up to date (cached)' replaced.log; then exit 1; fi
if cmp -s project-default.exe project-saved.exe; then exit 1; fi
project '/DEFAULTLIB:chosen /NODEFAULTLIB:Chosen.LIB'
build_project project-excluded
project '/DEFAULTLIB:chosen /DEFAULTLIB:fallback /DiSaLlOwLiB:Chosen.LIB'
build_project project-disallow-option
project '' disallow
build_project project-disallow-object
project '/NODEFAULTLIB /DEFAULTLIB:missing ../explicit.lib'
build_project project-explicit
project '/DEFAULTLIB:plugin -include:RegisterPlugin /INCLUDE:RegisterPlugin'
build_project project-registered
grep -aqF 'Meh Windows plugin registration' project-registered.exe
build_project project-registered > registered-warm.log 2>&1
grep -Fq 'up to date (cached)' registered-warm.log
project '/DEFAULTLIB:plugin'
build_project project-registered
if grep -aqF 'Meh Windows plugin registration' project-registered.exe; then exit 1; fi
project '/DEFAULTLIB:plugin /INCLUDE:'
if build_project project-invalid > project-invalid.log 2>&1; then exit 1; fi
grep -Fq 'missing Windows linker argument after /INCLUDE:' project-invalid.log
project '/NODEFAULTLIB -alternatename:value=redirect /ALTERNATENAME:redirect=backup_value ../alternate.lib'
build_project project-alternate
build_project project-alternate > alternate-warm.log 2>&1
grep -Fq 'up to date (cached)' alternate-warm.log
cp project-alternate.exe project-fallback.exe
project '/NODEFAULTLIB ../alternate.lib'
if build_project project-alternate > removed-alternate.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol value' removed-alternate.log
cmp project-fallback.exe project-alternate.exe

mkdir gnu-first gnu-second
cat > gnu-caller.c <<'C'
#pragma comment(lib, "gnu")
void ExitProcess(unsigned);
int gnu_value(void);
void entry(void) { ExitProcess(gnu_value()); }
C
sed 's/"gnu"/"gnu-first\/gnu"/' gnu-caller.c > gnu-qualified.c
for part in gnu-caller gnu-qualified; do
	"$clang" --target=x86_64-pc-windows-msvc -c "$part.c" -o "$part.obj"
done
"$llvm_bin/llvm-readobj" --coff-directives gnu-caller.obj | grep -Fq '/DEFAULTLIB:gnu.lib'
make_gnu_archive() {
	printf 'int gnu_value(void) { return %s; }\n' "$1" > gnu-provider.c
	"$clang" --target=x86_64-w64-windows-gnu -c gnu-provider.c -o gnu-provider.obj
	"$llvm_bin/llvm-ar" rcs gnu-first/libgnu.a gnu-provider.obj
}
gnu_link() {
	"$mld" --pe --entry entry -L gnu-first -L gnu-second gnu-caller.obj kernel.lib "$@"
}
make_gnu_archive 73
gnu_link -o gnu-standalone.exe
for excluded in gnu.lib LIBGNU.A; do
	if gnu_link --exclude-default-library "$excluded" -o gnu-excluded.exe > gnu-excluded.log 2>&1; then exit 1; fi
	grep -Fq 'undefined or discarded symbol gnu_value' gnu-excluded.log
done
if "$mld" --pe --entry entry gnu-qualified.obj kernel.lib -o gnu-qualified.exe > gnu-qualified.log 2>&1; then exit 1; fi
grep -Fq 'default library not found: gnu-first/gnu.lib' gnu-qualified.log

project '/LIBPATH:../gnu-first /LIBPATH:../gnu-second' gnu-caller
build_project project-gnu
build_project project-gnu > gnu-warm.log 2>&1
grep -Fq 'up to date (cached)' gnu-warm.log
cp project-gnu.exe project-gnu-initial.exe
make_gnu_archive 74
build_project project-gnu > gnu-replaced.log 2>&1
if grep -Fq 'up to date (cached)' gnu-replaced.log || cmp -s project-gnu.exe project-gnu-initial.exe; then exit 1; fi
cp project-gnu.exe project-gnu-fallback.exe
make_library gnu-second/gnu.lib 75 gnu_value
gnu_link -o gnu-exact.exe
gnu_link --exclude-default-library libgnu.a -o gnu-exact-excluded.exe
build_project project-gnu > gnu-exact.log 2>&1
if grep -Fq 'up to date (cached)' gnu-exact.log || cmp -s project-gnu.exe project-gnu-fallback.exe; then exit 1; fi
cp project-gnu.exe project-gnu-exact.exe
rm gnu-second/gnu.lib
build_project project-gnu > gnu-fallback.log 2>&1
if grep -Fq 'up to date (cached)' gnu-fallback.log; then exit 1; fi
cmp project-gnu.exe project-gnu-fallback.exe
rm gnu-first/libgnu.a
if build_project project-gnu > gnu-missing.log 2>&1; then exit 1; fi
grep -Fq 'default library not found: gnu.lib' gnu-missing.log
cmp project-gnu.exe project-gnu-fallback.exe

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for pair in 'gnu-standalone 73' 'gnu-exact 75' 'gnu-exact-excluded 75' 'project-gnu-initial 73' 'project-gnu-fallback 74' 'project-gnu-exact 75'; do
		set -- $pair
		rc=0
		"$WINDOWS_AMD64_RUNNER" "$work/$1.exe" || rc=$?
		test "$rc" -eq "$2"
	done
	for pair in 'default 73' 'excluded 74' 'disallow 74' 'disallow-explicit 73' 'precedence 75' 'explicit 75' 'no-registration 74' 'registered 74' 'alternate 77' 'strong 75' 'project-saved 73' 'project-default 76' 'project-excluded 74' 'project-disallow-option 74' 'project-disallow-object 74' 'project-explicit 75' 'project-fallback 77'; do
		set -- $pair
		rc=0
		"$WINDOWS_AMD64_RUNNER" "$work/$1.exe" || rc=$?
		if [ "$rc" -ne "$2" ]; then
			printf '%s returned %s (expected %s)\n' "$1.exe" "$rc" "$2" >&2
			exit 1
		fi
	done
fi
