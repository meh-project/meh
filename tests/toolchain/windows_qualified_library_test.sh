#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
mld=$3
work=$4
clang=$5
llvm_bin=$(dirname "$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)")

mkdir -p "$work/project" "$work/First.Dir" "$work/Second Path"
cd "$work"
compile() { "$clang" --target=x86_64-pc-windows-msvc -c "$1.c" -o "$1.obj"; }
provider() {
	printf 'int %s(void) { return %s; }\n' "$1" "$2" > provider.c
	compile provider
	"$llvm_bin/llvm-ar" rcs "$3" provider.obj
}
provider first 31 First.Dir/Provider.LIB
provider second 42 'Second Path/provider.lib'
cat > caller.c <<'C'
#pragma comment(lib, "first.dir\\provider")
#pragma comment(lib, "SECOND PATH/provider.lib")
void ExitProcess(unsigned);
int first(void);
int second(void);
void entry(void) { ExitProcess(first() + second()); }
C
compile caller
printf 'LIBRARY KERNEL32.dll\nEXPORTS\n ExitProcess\n' > kernel.def
"$llvm_bin/llvm-dlltool" -m i386:x86-64 -d kernel.def -l kernel.lib

link() { "$mld" --pe --entry entry caller.obj kernel.lib "$@"; }
link -o relative.exe
link --default-library "$work/First.Dir/Provider.LIB" -o absolute.exe
if link --exclude-default-library 'second path\provider' -o ignored.exe > ignored.log 2>&1; then exit 1; fi
grep -Fq 'undefined or discarded symbol second' ignored.log
test ! -e ignored.exe

cat > project/main.meh <<'MEH'
fn main() int64 { ret 0 }
MEH
cat > project/mehkfile <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("win/qualified-libraries")
	app = p.Binary("app")
	app.Source("main.meh")
	app.LinkFlags("release", "/ENTRY:entry ../caller.obj /LIBPATH:..")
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
provider second 43 'Second Path/provider.lib'
build > changed.log 2>&1
if grep -Fq 'up to date (cached)' changed.log || cmp -s before.exe project.exe; then exit 1; fi
cp project.exe after.exe
mv 'Second Path/provider.lib' removed.lib
if build > missing.log 2>&1; then exit 1; fi
grep -Fq 'default library not found: SECOND PATH/provider.lib' missing.log
cmp project.exe after.exe

if [ -n "${WINDOWS_AMD64_RUNNER:-}" ]; then
	for pair in 'relative 73' 'absolute 73' 'before 73' 'project 74'; do
		set -- $pair
		rc=0
		"$WINDOWS_AMD64_RUNNER" "$work/$1.exe" || rc=$?
		test "$rc" -eq "$2"
	done
fi
