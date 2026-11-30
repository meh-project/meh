#!/bin/sh
set -eu
compiler=${1:?usage: output_safety_test.sh COMPILER STDLIB}
stdlib=${2:?standard library required}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
case "$stdlib" in /*) ;; *) stdlib=$PWD/$stdlib ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-output-safety.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Output safety artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR=$work/cache
export MEHPROCS=1
unset MEH_BACKEND
cd "$work"
mkdir source project
printf 'fn main() int64 { ret 0 }\n' >source/main.meh
cp source/main.meh project/main.meh
cat >project/mehkfile <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/tests/output")
	b = p.Binary("app")
	b.Source("main.meh")
	p.Directory("deploy")
	mehk.AddProject(p)
}
MEH
invoke() {
	action=$1; shift
	"$compiler" "$action" --stdlib "$stdlib" "$@" >stdout 2>stderr
}
refuse() {
	if invoke "$@"; then printf 'unexpected success: %s\n' "$*" >&2; exit 1; fi
}
printf 'keep these bytes\n' >foreign
cp foreign app
refuse build --runtime none source -o app
cmp foreign app
refuse run --runtime none source/main.meh -o app
cmp foreign app
mkdir -p build/run
cp foreign build/run/main
refuse run --runtime none source/main.meh
cmp foreign build/run/main
invoke clean --dry-run source/main.meh
[ ! -s stdout ]
invoke clean source/main.meh
cmp foreign build/run/main
invoke run --force --runtime none source/main.meh
invoke clean --dry-run source/main.meh
grep -Fx 'build/run/main' stdout
[ -x build/run/main ]
invoke clean source/main.meh
[ ! -e build/run/main ]
cp foreign project/app
invoke clean project
cmp foreign project/app
mkdir project/deploy
cp foreign project/deploy/user.txt
invoke clean project
cmp foreign project/deploy/user.txt
refuse build --runtime none --record absent/record.json -o record-app source/main.meh
[ ! -e record-app ]
refuse build --runtime none --record same-output -o same-output source/main.meh
jq -e '.status == 1' same-output >/dev/null
refuse run --runtime none --binary missing project
cmp foreign project/app

rm project/app
cp foreign archive.tgz
refuse package --static-runtime --static-stdlib --format tgz -o "$PWD/archive.tgz" project
cmp foreign archive.tgz
invoke package --static-runtime --static-stdlib --force --format tgz -o "$PWD/archive.tgz" project
tar -tzf archive.tgz >/dev/null
invoke package --static-runtime --static-stdlib --format tgz -o "$PWD/archive.tgz" project
cp foreign archive.tgz
refuse package --static-runtime --static-stdlib --format tgz -o "$PWD/archive.tgz" project
cmp foreign archive.tgz

printf 'fn Answer() int64 { ret 23 }\n' >leaf.meh
ln -s missing output.ll
refuse emit-ir --freestanding --runtime none --target wasi/wasm32 leaf.meh -o output.ll
[ -L output.ll ] && [ ! -e missing ]
rm output.ll
ln -s foreign output.ll
refuse emit-ir --force --freestanding --runtime none --target wasi/wasm32 leaf.meh -o output.ll
cmp foreign output.ll
invoke emit-ir --freestanding --runtime none --target wasi/wasm32 leaf.meh -o owned.ll
invoke emit-ir --freestanding --runtime none --target wasi/wasm32 leaf.meh -o owned.ll

mkdir -p script-root/mehc/script-lib script-out
: >script-root/mehkfile
printf 'module example.com/tests/script\n\nmeh v1\n' >script-root/mehc/meh.mod
cp leaf.meh script-root/mehc/leaf.meh
printf 'int abi_shim(void) { return 42; }\n' >script-root/mehc/script-lib/mehscript.c
printf '/* generated */\n' >script-root/mehc/mehscript.h
cp foreign script-out/mehscript.h
export MEH_SCRIPT_SOURCE=$work/script-root
refuse script-lib --static-runtime --static-stdlib -o script-out/libfixture.a
cmp foreign script-out/mehscript.h
[ ! -e script-out/libfixture.a ]
invoke script-lib --static-runtime --static-stdlib --force -o script-out/libfixture.a
cmp script-root/mehc/mehscript.h script-out/mehscript.h
test -s script-out/libfixture.a
mkdir script-default
invoke script-lib --static-runtime --static-stdlib -o script-default/libmehscript.a
cmp script-root/mehc/mehscript.h script-default/mehscript.h

printf 'Output safety checks passed\n'
