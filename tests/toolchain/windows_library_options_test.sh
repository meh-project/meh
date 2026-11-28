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
	printf 'int value(void) { return %s; }\n' "$2" > provider.c
	"$clang" --target=x86_64-pc-windows-msvc -c provider.c -o provider.obj
	"$llvm_bin/llvm-ar" rcs "$1" provider.obj
}
make_library 'sdk path/chosen.lib' 73
make_library 'sdk path/fallback.lib' 74
make_library explicit.lib 75
make_library env/chosen.lib 76
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

link() {
	"$mld" --pe --entry entry -L 'sdk path' caller.obj kernel.lib "$@"
}
link --default-library chosen -o default.exe
link --default-library chosen --exclude-default-library Chosen.LIB -o excluded.exe
link --default-library chosen explicit.lib -o precedence.exe
link --no-default-libraries --default-library missing explicit.lib -o explicit.exe
if link --no-default-libraries --default-library chosen -o unresolved.exe > unresolved.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol value' unresolved.log

printf 'fn main() int64 { ret 0 }\n' > project/main.meh
project() {
	cat > project/mehkfile <<MEHK
@inc mehk
fn targets()
{
	p = mehk.Project("win/library-options")
	app = p.Binary("app")
	app.Source("main.meh")
	app.LinkFlags("release", "/ENTRY:entry ../caller.obj \"/LIBPATH:../sdk path\" $1")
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
project '/NODEFAULTLIB /DEFAULTLIB:missing ../explicit.lib'
build_project project-explicit

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for pair in 'default 73' 'excluded 74' 'precedence 75' 'explicit 75' 'project-saved 73' 'project-default 76' 'project-excluded 74' 'project-explicit 75'; do
		set -- $pair
		rc=0
		"$WINDOWS_AMD64_RUNNER" "$work/$1.exe" || rc=$?
		if [ "$rc" -ne "$2" ]; then
			printf '%s returned %s (expected %s)\n' "$1.exe" "$rc" "$2" >&2
			exit 1
		fi
	done
fi
