#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
llvm_bin=$(dirname "$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)")

mkdir -p "$work/project" "$work/sdk path" "$work/other"
cd "$work"
cat > caller.c <<'C'
#pragma comment(lib, "provider.lib")
#pragma comment(lib, "fallback.lib")
void ExitProcess(unsigned);
int value(void);
void entry(void) { ExitProcess(value()); }
C
"$clang" --target=x86_64-pc-windows-msvc -c caller.c -o caller.obj
provider() {
	printf 'int value(void) { return %s; }\n' "$2" > provider.c
	"$clang" --target=x86_64-pc-windows-msvc -c provider.c -o provider.obj
	"$llvm_bin/llvm-ar" rcs "$1" provider.obj
}
provider 'sdk path/provider.lib' 73
provider fallback.lib 74
provider other/provider.lib 75
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

link() { "$mld" --pe --entry entry -L 'sdk path' caller.obj kernel.lib "$@"; }
link --exclude-default-library 'sdk path/provider.lib' -o excluded.exe
link --exclude-default-library 'other/provider.lib' -o unrelated.exe
link --exclude-default-library 'sdk path/provider.lib' 'sdk path/provider.lib' -o explicit.exe
mv 'sdk path/provider.lib' saved.lib
printf 'invalid archive' > 'sdk path/provider.lib'
link --exclude-default-library 'sdk path/provider.lib' -o unread.exe
mv saved.lib 'sdk path/provider.lib'

printf 'fn main() int64 { ret 0 }\n' > project/main.meh
cat > project/mehkfile <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("win/library-exclusion")
	app = p.Binary("app")
	app.Source("main.meh")
	app.LinkFlags("release", "/ENTRY:entry ../caller.obj \"/LIBPATH:../sdk path\" /LIBPATH:.. /NODEFAULTLIB:other/alias.lib")
	mehk.AddProject(p)
}
MEH
build() (
	cd project
	"$compiler" build . --stdlib "$stdlib" --target windows/amd64 --runtime none -o ../project.exe
)
build
cp project.exe before.exe
build > warm.log 2>&1
grep -Fq 'up to date (cached)' warm.log
ln -s '../sdk path/provider.lib' other/alias.lib
build > changed.log 2>&1
if grep -Fq 'up to date (cached)' changed.log || cmp -s before.exe project.exe; then exit 1; fi
build > changed-warm.log 2>&1
grep -Fq 'up to date (cached)' changed-warm.log

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for pair in 'excluded 74' 'unrelated 73' 'explicit 73' 'unread 74' 'before 73' 'project 74'; do
		set -- $pair
		rc=0
		"$WINDOWS_AMD64_RUNNER" "$work/$1.exe" || rc=$?
		test "$rc" -eq "$2"
	done
fi
