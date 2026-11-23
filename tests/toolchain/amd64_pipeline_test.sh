#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_pipeline_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-pipeline.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Pipeline artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
run() { if ! "$@" > "$tmp/command.log" 2>&1; then cat "$tmp/command.log" >&2; exit 1; fi; }
pipeline_timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$pipeline_timeout" ] || { printf 'A timeout utility is required for loop execution controls\n' >&2; exit 1; }
case "$(uname -s):$(uname -m)" in
	Darwin:*) target=darwin/amd64 ;;
	Linux:x86_64) target=linux/amd64 ;;
	*) printf 'An amd64 execution host or Rosetta is required\n' >&2; exit 1 ;;
esac
for pipeline in legacy local registers; do
	run env MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$tmp/$pipeline.o"
done
cp "$tmp/legacy.o" "$tmp/expected-legacy.o"
for policy in none debug; do
	run env MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=registers MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --opt "$policy" --force -o "$tmp/legacy.o"
	cmp "$tmp/legacy.o" "$tmp/expected-legacy.o"
done
run env MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=local MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --opt size --force -o "$tmp/local.o"
cp "$tmp/local.o" "$tmp/expected-local.o"
run env MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=registers MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --opt size --force -o "$tmp/local.o"
cmp "$tmp/local.o" "$tmp/expected-local.o"
for policy in none debug balanced speed size aggressive; do
	expected=registers
	case "$policy" in none|debug) expected=legacy;; size) expected=local;; esac
	run env MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$expected" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --opt "$policy" --force -o "$tmp/policy.o"
	cp "$tmp/policy.o" "$tmp/expected-policy.o"
	run env MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE= MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --opt "$policy" --force -o "$tmp/policy.o"
	cmp "$tmp/policy.o" "$tmp/expected-policy.o"
done
printf 'AMD64 pipeline policy defaults and override controls passed\n'
case "$target" in
	darwin/amd64) run "${CC:-cc}" -arch x86_64 -O2 -frounding-math "$root/tests/toolchain/fixtures/amd64_pipeline/driver.c" "$tmp/legacy.o" "$tmp/local.o" "$tmp/registers.o" -o "$tmp/check" ;;
	*) run "${CC:-cc}" -O2 -frounding-math "$root/tests/toolchain/fixtures/amd64_pipeline/driver.c" "$tmp/legacy.o" "$tmp/local.o" "$tmp/registers.o" -lm -o "$tmp/check" ;;
esac
run "$pipeline_timeout" -k 2 30 "$tmp/check"; cat "$tmp/command.log"
if [ "$target" = linux/amd64 ]; then
	run sh "$root/tests/toolchain/amd64_pipeline_linux_test.sh" "$tmp"; cat "$tmp/command.log"
fi
printf 'keep existing output\n' > "$tmp/output.o"
cp "$tmp/output.o" "$tmp/expected"
if MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=invalid "$compiler" build "$root/tests/toolchain/fixtures/amd64_pipeline/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$tmp/output.o" > "$tmp/reject.log" 2>&1; then exit 1; fi
grep -Fq 'unknown MEH_AMD64_PIPELINE' "$tmp/reject.log"
cmp "$tmp/output.o" "$tmp/expected"
