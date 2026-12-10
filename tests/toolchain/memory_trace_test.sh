#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: memory_trace_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"
work=$(mktemp -d "$TMPDIR/meh-memory-trace.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Memory trace artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR=${MEH_CACHE_DIR:-"$work/cache"}
timeout=$(command -v gtimeout || command -v timeout)
unset MEH_MEMORY_TRACE_OUTPUT MEH_MEMORY_TRACE_MAX_EVENTS MEH_MEMORY_TRACE_MAX_OBJECTS MEH_LEAK MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT MEH_MEMORY_STATS MEH_CORO_STATS
fixture="$root/tests/toolchain/fixtures/memory_trace/main.meh"
fail() { cat "$work/build.log" "$work/stderr" 2>/dev/null >&2 || true; printf '%s\n' "$*" >&2; exit 1; }
for backend in ${MEH_TRACE_BACKENDS:-native}; do
	selected_compiler=$compiler
	selection=
	if [ "$backend" = llvm ]; then
		selected_compiler=${MEH_TEST_LLVM_COMPILER:?set MEH_TEST_LLVM_COMPILER to the historical compiler}
		selection=llvm
	fi
	MEH_BACKEND="$selection" "$timeout" -k 5 180 "$selected_compiler" build "$fixture" --stdlib "$stdlib" --static-runtime --static-stdlib --runtime full --profile-symbols --strip never -F -o "$work/program" > "$work/build.log" 2>&1 || fail 'full trace build failed'
	for scenario in normal truncated overflow; do
		capacity=100000; objects=65536
		[ "$scenario" != truncated ] || capacity=8
		[ "$scenario" != overflow ] || objects=16
		MEHPROCS=2 MEH_MEMORY_TRACE_OUTPUT="$work/$scenario.trace" MEH_MEMORY_TRACE_MAX_EVENTS="$capacity" MEH_MEMORY_TRACE_MAX_OBJECTS="$objects" "$timeout" -k 2 20 "$work/program" > "$work/stdout" 2> "$work/stderr" || fail 'trace run failed'
		[ "$(cat "$work/stdout")" = 104 ] || fail 'tracing changed output'
		"$compiler" script --stdlib "$stdlib" "$root/scripts/memory-trace.meh" --events "$work/$scenario.trace" "$work/program" > "$work/$scenario.json" || fail 'trace decoding failed'
	done
	"$compiler" script --stdlib "$stdlib" "$root/tests/toolchain/memory_trace_assert.meh" "$work" || fail 'trace assertions failed'
	"$timeout" -k 2 20 "$work/program" > "$work/stdout" 2> "$work/stderr" || fail 'full runtime without tracing failed'
	[ "$(cat "$work/stdout")" = 104 ] && [ ! -s "$work/stderr" ] || fail 'disabled tracing changed output'
	cp "$work/normal.trace" "$work/bad.trace"
	printf x >> "$work/bad.trace"
	if "$compiler" script --stdlib "$stdlib" "$root/scripts/memory-trace.meh" "$work/bad.trace" "$work/program" > "$work/stdout" 2> "$work/stderr"; then fail 'decoder accepted a malformed trace'; fi
	MEH_BACKEND="$selection" "$timeout" -k 5 180 "$selected_compiler" build "$fixture" --stdlib "$stdlib" --static-runtime --static-stdlib --runtime auto --strip never -F -o "$work/ordinary" > "$work/build.log" 2>&1 || fail 'ordinary build failed'
	MEH_MEMORY_TRACE_OUTPUT="$work/unexpected.trace" "$timeout" -k 2 20 "$work/ordinary" > "$work/stdout" 2> "$work/stderr" || fail 'ordinary run failed'
	[ "$(cat "$work/stdout")" = 104 ] && [ ! -e "$work/unexpected.trace" ] || fail 'ordinary build activated tracing'
	nm "$work/ordinary" > "$work/symbols"
	if grep -q 'memoryTrace' "$work/symbols"; then fail 'ordinary binary retained memory trace helpers/state'; fi
	if strings "$work/ordinary" | grep -q 'MEH_MEMORY_TRACE'; then fail 'ordinary binary retained trace controls'; fi
	printf 'Memory tracing (%s): concurrent records, identities, bounds and release exclusion passed\n' "$backend"
done
