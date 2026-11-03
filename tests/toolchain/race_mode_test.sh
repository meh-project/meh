#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
seed="${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-race-mode.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "race_mode_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
		--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/stage2.log" 2>&1
then
	cat "$tmp/stage2.log" >&2
	fail "could not build stage2"
fi

MEH_CACHE_DIR="$tmp/race-cache" "$tmp/stage2" \
	build --sanitize=thread "$root/tests/toolchain/os_progname.meh" \
	-o "$tmp/race" --force >"$tmp/race.log" 2>&1 || {
	cat "$tmp/race.log" >&2
	fail "race build failed"
}

[ -x "$tmp/race" ] || fail "race build did not produce an executable"
case "$(uname -s)" in
	Darwin) otool -L "$tmp/race" >"$tmp/race.dependencies" || fail "could not inspect race executable dependencies" ;;
	Linux) ldd "$tmp/race" >"$tmp/race.dependencies" || fail "could not inspect race executable dependencies" ;;
	*) fail "unsupported host for race dependency check" ;;
esac
if grep -Eq 'libmeh_(runtime|std)\.(dylib|so)' "$tmp/race.dependencies"; then
	cat "$tmp/race.dependencies" >&2
	fail "default race build linked an uninstrumented shared Meh library"
fi
nm "$tmp/race" >"$tmp/race.symbols" || fail "could not inspect race executable symbols"
grep -q '__tsan' "$tmp/race.symbols" || fail "default race build lacks ThreadSanitizer symbols"
"$tmp/race" >"$tmp/run.log" 2>&1 || {
	cat "$tmp/run.log" >&2
	fail "race executable failed"
}

grep -q '^os\.Progname ok$' "$tmp/run.log" || fail "race executable output was unexpected"

if MEH_CACHE_DIR="$tmp/external-cache" "$tmp/stage2" \
	build --sanitize=thread --shared-runtime external "$root/tests/toolchain/os_progname.meh" \
	-o "$tmp/external-race" --force >"$tmp/external-runtime.log" 2>&1
then
	fail "race build unexpectedly accepted an external Meh runtime"
fi
grep -Fq -- '--sanitize=thread requires an embedded Meh runtime' "$tmp/external-runtime.log" || {
	cat "$tmp/external-runtime.log" >&2
	fail "explicit external runtime rejection lacked TSan guidance"
}

MEH_CACHE_DIR="$tmp/reference-cache" "$tmp/stage2" \
	build "$root/tests/toolchain/race_reference.meh" -o "$tmp/reference" --force \
	>"$tmp/reference-build.log" 2>&1 || {
	cat "$tmp/reference-build.log" >&2
	fail "explicit native race reference failed to link"
}
"$tmp/reference" >"$tmp/reference.log" 2>&1 || {
	cat "$tmp/reference.log" >&2
	fail "explicit native race reference failed to run"
}
grep -q '^native race reference ok$' "$tmp/reference.log" || fail "native race reference was not exercised"

MEH_CACHE_DIR="$tmp/race-test-cache" "$tmp/stage2" \
	test --sanitize=thread "$root/tests/concurrency/state_transitions.meh" \
		>"$tmp/synchronised.log" 2>&1 || {
	cat "$tmp/synchronised.log" >&2
	fail "synchronised concurrency tests failed under race mode"
}

grep -q '^ok testSynchronisationResults ' "$tmp/synchronised.log" || \
	fail "race test did not exercise the synchronisation fixture"

MEH_CACHE_DIR="$tmp/racy-cache" "$tmp/stage2" \
	build --sanitize=thread --workers=3 "$root/tests/toolchain/race_meh.meh" \
		-o "$tmp/racy-bin" --force >"$tmp/racy-build.log" 2>&1 || {
	cat "$tmp/racy-build.log" >&2
	fail "native racy program failed to build"
}

if "$tmp/racy-bin" >"$tmp/racy.log" 2>&1
then
	cat "$tmp/racy.log" >&2
	fail "race test unexpectedly accepted a native data race"
fi

grep -qi 'ThreadSanitizer.*data race' "$tmp/racy.log" || {
	cat "$tmp/racy.log" >&2
	fail "race test failed without a Meh data-race report"
}

MEH_CACHE_DIR="$tmp/ir-cache" "$tmp/stage2" \
	emit-ir "$root/tests/toolchain/race_meh.meh" -o "$tmp/plain.ll" --force \
	>"$tmp/plain-ir.log" 2>&1 || fail "plain IR emission failed"
! grep -q 'sanitize_thread' "$tmp/plain.ll" || fail "plain IR retained race instrumentation"

MEH_CACHE_DIR="$tmp/ir-race-cache" "$tmp/stage2" \
	emit-ir --sanitize=thread "$root/tests/toolchain/race_meh.meh" -o "$tmp/race.ll" --force \
	>"$tmp/race-ir.log" 2>&1 || fail "race IR emission failed"
grep -q 'sanitize_thread' "$tmp/race.ll" || fail "race IR lacks ThreadSanitizer instrumentation"

case "$(uname -s):$(uname -m)" in
	Darwin:arm64) explicit_native_target='darwin/arm64' ;;
	Darwin:x86_64) explicit_native_target='darwin/x86_64' ;;
	Linux:aarch64|Linux:arm64) explicit_native_target='linux/arm64' ;;
	Linux:x86_64) explicit_native_target='linux/x86_64' ;;
	*) explicit_native_target='linux/arm64' ;;
esac

for flags in '--sanitize=thread --static' '--sanitize=thread --sanitize=address' \
	'--sanitize=thread -T linux/arm64' "--sanitize=thread -T $explicit_native_target"
do
	if  MEH_CACHE_DIR="$tmp/reject-cache" "$tmp/stage2" \
		build $flags "$root/tests/toolchain/os_progname.meh" -o "$tmp/rejected" --force \
		>"$tmp/reject.log" 2>&1
	then
		fail "unsupported race configuration succeeded: $flags"
	fi
	grep -Eqi 'race|thread' "$tmp/reject.log" || fail "unsupported race configuration gave no race guidance: $flags"
done
echo "race mode: ok"
