#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
compiler=${MEHC:-$root/mehc/mehc}
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-ir-anonymisation.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then
		rm -rf "$tmp"
	else
		printf 'IR anonymisation artefacts: %s\n' "$tmp" >&2
	fi
}
trap cleanup EXIT

export MEH_CACHE_DIR=$tmp/cache
run_compiler() {
	if [ -n "${MEH_TEST_STDLIB:-}" ]; then
		"$compiler" "$@" --stdlib "$MEH_TEST_STDLIB"
	else
		"$compiler" "$@"
	fi
}

# The Darwin runtime assembly mentions pthread_self in a comment. That must
# never turn the system import into an anonymous, unresolved runtime symbol.
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64)
		mkdir "$tmp/import"
		cat > "$tmp/import/main.meh" <<'MEH'
extern fn pthread_self() uint64
fn main() int64 { if pthread_self() == 0 { ret 1 }; ret 0 }
MEH
		run_compiler emit-ir "$tmp/import/main.meh" --static-runtime --static-stdlib -o "$tmp/import.ll" --force >/dev/null
		grep -Fxq 'declare i64 @pthread_self()' "$tmp/import.ll"
		MEH_BACKEND=llvm run_compiler build "$tmp/import/main.meh" --static-runtime --static-stdlib -o "$tmp/import-test" --force >/dev/null
		"$tmp/import-test"
		;;
esac

run_compiler emit-ir "$root/examples/basics/hello.meh" -o "$tmp/one.ll" --force >/dev/null
run_compiler emit-ir "$root/examples/basics/hello.meh" -o "$tmp/two.ll" --force >/dev/null
cmp "$tmp/one.ll" "$tmp/two.ll"

mkdir -p "$tmp/left" "$tmp/right"
cp "$root/examples/basics/hello.meh" "$tmp/left/main.meh"
cp "$root/examples/basics/hello.meh" "$tmp/right/main.meh"
run_compiler emit-ir "$tmp/left/main.meh" -o "$tmp/left.ll" --force >/dev/null
run_compiler emit-ir "$tmp/right/main.meh" -o "$tmp/right.ll" --force >/dev/null
cmp "$tmp/left.ll" "$tmp/right.ll"

grep -q '^define internal .* @f[0-9]' "$tmp/one.ll"
grep -q '^@g[0-9].* = private ' "$tmp/one.ll"
grep -q '^%t[0-9].* = type ' "$tmp/one.ll"
grep -q '^define i32 @main' "$tmp/one.ll"
# Runtime mehfn names are a stable ABI; private user and assembly names are anonymous.
if grep -Eq '@meh_(tls|syscall|current|crc32|profile)|%dfdeflate|%meh\.|@const\.' "$tmp/one.ll"; then
	echo 'non-debug IR retained an internal identifier' >&2
	exit 1
fi

run_compiler emit-ir "$root/examples/basics/hello.meh" -O debug -o "$tmp/debug.ll" --force >/dev/null
grep -q '@mehfn\.' "$tmp/debug.ll"
grep -q '%meh\.str = type' "$tmp/debug.ll"

for mode in '--debug-info' '--profile-symbols' '--sanitize=address'; do
	run_compiler emit-ir "$root/examples/basics/hello.meh" "$mode" -o "$tmp/readable.ll" --force >/dev/null
	grep -q '@mehfn\.' "$tmp/readable.ll"
	grep -q '%meh\.str = type' "$tmp/readable.ll"
done
