#!/bin/sh
# Exercise focused crypto and post-quantum API fixtures with one compiler.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
runtime_args=${MEH_TEST_RUNTIME_ARGS:-}
[ -x "$compiler" ] || { echo "crypto api: compiler is not executable: $compiler" >&2; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-crypto-api.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM

run_fixture()
{
	name=$1
	source=$2
	shift 2
	directory="$work/$name"
	mkdir "$directory"
	generated="$directory/main.meh"
	cp "$source" "$generated"
	{
		printf '\nfn main()\n{\n\tfailures = 0\n'
		for test_name in "$@"; do
			printf '\tt = new test.Tester\n\t%s(t)\n' "$test_name"
			printf '\tfailures = failures + t.summary("%s")\n' "$test_name"
		done
		printf '\texit(failures)\n}\n'
	} >>"$generated"
	MEH_CACHE_DIR="$directory/cache" "$compiler" build \
		$runtime_args "$generated" -o "$directory/test" --force >/dev/null
	MEHPROCS=4 "$directory/test"
}

run_fixture crypto "$root/tests/toolchain/cryptopkg.meh" testP256PrivateVector testCrypto
run_fixture mldsa-44-87 "$root/tests/toolchain/mldsavariants.meh" testMLDSAVariants
run_fixture mldsa-65 "$root/tests/toolchain/mldsapkg.meh" testMLDSApkg
run_fixture mlkem-768 "$root/tests/toolchain/mlkem768pkg.meh" testMLKEM768pkg
run_fixture mlkem-1024 "$root/tests/toolchain/mlkempkg.meh" testMLKEMpkg
echo "focused crypto API tests passed"
