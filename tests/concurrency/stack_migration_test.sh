#!/bin/sh
# Coroutine stack migration must repoint the copied frame chain. A migrated
# parent frame that still referenced the old arena slot saw the next coroutine's
# descriptor instead of its own, so nested coroutines never completed.
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${1:-mehc}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
stage1=false
case "$compiler" in
	*/build/standalone-v0/mehc)
	stage1=true
;;
esac

build()
{
	output="$1"
	shift
	if $stage1; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/cache-$output" "$compiler" build \
			"$root/tests/concurrency/stack_migration.meh" -o "$tmp/$output" \
			--runtime full --stdlib "$root/stdlib" --force "$@" >/dev/null
		return
	fi
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_CACHE_DIR="$tmp/cache-$output" "$compiler" build \
		"$root/tests/concurrency/stack_migration.meh" -o "$tmp/$output" \
		--runtime full --stdlib "$root/stdlib" --force "$@" >/dev/null
}

run_case()
{
	name="$1"
	binary="$2"
	shift 2
	# A broken frame chain leaves the program running after its final result, so
	# every case is bounded rather than waiting for a hang to time out.
	if ! env MEHPROCS=4 "$@" perl -e 'alarm 60; exec @ARGV' \
		"$tmp/$binary" >"$tmp/$name.out" 2>&1; then
		echo "stack migration: $name failed" >&2
		cat "$tmp/$name.out" >&2
		exit 1
	fi
	grep -q '^stack migration ok$' "$tmp/$name.out" || {
		echo "stack migration: $name produced unexpected output" >&2
		cat "$tmp/$name.out" >&2
		exit 1
	}
}

build debug --debug-info
run_case debug debug
run_case debug-deep debug env MEH_MIGRATION_DEPTH=9
run_case debug-single debug env MEHPROCS=1

build opt0 -O none
run_case opt0 opt0
run_case opt0-deep opt0 env MEH_MIGRATION_DEPTH=9

build opt3 -O aggressive
run_case opt3 opt3
run_case opt3-deep opt3 env MEH_MIGRATION_DEPTH=9

echo "stack migration: ok"
