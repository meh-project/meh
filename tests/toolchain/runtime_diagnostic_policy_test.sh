#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: runtime_diagnostic_policy_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-diagnostic-policy.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Runtime policy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR=${MEH_CACHE_DIR:-"$tmp/cache"}
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
fixture="$root/tests/toolchain/fixtures/runtime_diagnostic_policy.meh"
fail() { cat "$tmp/build.log" "$tmp/stderr" 2>/dev/null >&2 || true; printf '%s\n' "$*" >&2; exit 1; }
check_stdout() { [ "$(cat "$tmp/stdout")" = 'runtime diagnostic policy ok' ] || fail 'runtime control returned unexpected output'; }
for backend in ${MEH_POLICY_BACKENDS:-native}; do
	selected_compiler=$compiler
	selection=
	if [ "$backend" = llvm ]; then
		selected_compiler=${MEH_TEST_LLVM_COMPILER:?set MEH_TEST_LLVM_COMPILER to the historical compiler}
		selection=llvm
	fi
	for mode in auto symbols unoptimised full; do
		set -- --runtime auto --strip never
		case "$mode" in
			symbols) set -- "$@" --profile-symbols ;;
			unoptimised) set -- "$@" --opt none ;;
			full) set -- --runtime full --strip never ;;
		esac
		if [ "$backend" = native ]; then set -- "$@" --linker mld
		elif [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- "$@" --linker "$MEH_TEST_LLVM_LINKER"; fi
		if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$selected_compiler" build "$fixture" --stdlib "$stdlib" --static-runtime --static-stdlib "$@" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail "$backend/$mode build failed"; fi
		if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then fail 'native policy check selected LLVM'; fi
		if [ "$mode" = full ]; then
			if ! MEHPROCS=1 MEH_LEAK=1 MEH_MEMORY_STATS=1 MEH_CORO_STATS=1 MEH_PROFILE_OUTPUT="$tmp/profile" MEH_PROFILE_MAX_SAMPLES=8 MEH_CORO_TRACE_OUTPUT="$tmp/trace" MEH_CORO_TRACE_MAX_EVENTS=64 "$timeout" -k 2 15 "$tmp/program" sample > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'full diagnostics failed'; fi
			grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr" || fail 'full cleanup leaked'
			grep -q '^meh memory stats:' "$tmp/stderr" || fail 'memory statistics missing'
			grep -q '^meh coro stats:' "$tmp/stderr" || fail 'coroutine statistics missing'
			awk '$1 == "samples" && $2 >= 1 && $2 <= 8 { ok=1 } END { exit !ok }' "$tmp/profile" || fail 'CPU profiler captured no sample'
			grep -Eq '^sample ([0-9]+:[0-9a-f]+|unresolved:[0-9a-f]+)$' "$tmp/profile" || fail 'CPU sample missing'
			grep -q '^event ' "$tmp/trace" || fail 'coroutine trace captured no event'
			if ! MEHPROCS=1 MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/program" leak > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'negative leak control failed'; fi
			grep -Eq '^meh leak report: [1-9][0-9]* object\(s\) never freed' "$tmp/stderr" || fail 'real managed cycle was not detected'
		else
			if ! MEHPROCS=1 MEH_LEAK=1 MEH_MEMORY_STATS=1 MEH_CORO_STATS=1 MEH_PROFILE_OUTPUT="$tmp/profile" MEH_CORO_TRACE_OUTPUT="$tmp/trace" "$timeout" -k 2 15 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'release control failed'; fi
			[ ! -s "$tmp/stderr" ] && [ ! -e "$tmp/profile" ] && [ ! -e "$tmp/trace" ] || fail 'release environment activated telemetry'
			nm "$tmp/program" > "$tmp/symbols" 2>&1
			# The register/unregister ABI entries may remain as no-op stubs for
			# older clients; their registry and implementation helpers may not.
			if grep -Eq 'leak(Head|Enabled|Lock|IsEnabled|Enable|Report|Kind)|coroTrace(Emit|Enabled|EventCount)|coro(Arena|Slab|Pool|Exec|Park|Spawn)Stats|sched(Stats|Timing)|chanStats|memoryStats(Data|Add)|meh_profile_(install|disable)|profile(Samples|Count|Start)' "$tmp/symbols"; then fail 'release retained diagnostic code or state'; fi
			if command -v otool >/dev/null 2>&1; then
				if otool -tvV "$tmp/program" | grep -Eq '[[:space:]](bl|callq?)[[:space:]].*(leakRegister|leakUnregister|memoryStatsAdd|coroTraceEmit)'; then fail 'release retained diagnostic calls'; fi
			fi
			if strings "$tmp/program" | grep -Eq 'MEH_(LEAK|PROFILE|CORO_TRACE|CORO_STATS|MEMORY_STATS)|meh (leak report|profiler|memory stats|coro stats)'; then fail 'release retained diagnostic payload'; fi
		fi
		check_stdout
		rm -f "$tmp/program" "$tmp/profile" "$tmp/trace"
	done
	set --
	if [ "$backend" = native ]; then set -- --linker mld
	elif [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- --linker "$MEH_TEST_LLVM_LINKER"; fi
	if ! MEHPROCS=1 "$timeout" -k 5 90 "$compiler" run "$fixture" --stdlib "$stdlib" --static-runtime --static-stdlib "$@" --leakcheck --quiet --force -o "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'focused leak build/run failed'; fi
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr" || fail 'focused cleanup leaked'
	check_stdout
	if ! env -u MEH_LEAK MEHPROCS=1 MEH_MEMORY_STATS=1 MEH_CORO_STATS=1 MEH_PROFILE_OUTPUT="$tmp/profile" MEH_CORO_TRACE_OUTPUT="$tmp/trace" "$timeout" -k 2 15 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'focused diagnostic environment control failed'; fi
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr" || fail 'focused cleanup leaked under diagnostic environment'
	check_stdout
	[ "$(wc -l < "$tmp/stderr")" -eq 1 ] && [ ! -e "$tmp/profile" ] && [ ! -e "$tmp/trace" ] || fail 'focused leak checking activated other telemetry'
	if ! env -u MEH_LEAK "$timeout" -k 2 15 "$tmp/program" leak > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'focused negative leak control failed'; fi
	grep -Eq '^meh leak report: [1-9][0-9]* object\(s\) never freed' "$tmp/stderr" || fail 'focused tracking missed a managed cycle'
	check_stdout
	rm "$tmp/program"
	if ! "$timeout" -k 5 90 "$compiler" run "$fixture" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib "$@" --leakcheck --quiet --force -o "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'combined full and leak build/run failed'; fi
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr" || fail 'combined full and leak cleanup leaked'
	check_stdout
	if ! env -u MEH_LEAK "$timeout" -k 2 15 "$tmp/program" leak > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'combined full and leak direct control failed'; fi
	grep -Eq '^meh leak report: [1-9][0-9]* object\(s\) never freed' "$tmp/stderr" || fail 'combined full and leak tracking depended on MEH_LEAK'
	check_stdout
	rm "$tmp/program"
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$selected_compiler" build "$root/tests/toolchain/fixtures/runtime_diagnostic_names.meh" --stdlib "$stdlib" --runtime auto --static-runtime --static-stdlib "$@" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'user diagnostic-name control build failed'; fi
	if ! "$timeout" -k 2 15 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'runtime policy changed user declarations'; fi
	[ "$(cat "$tmp/stdout")" = 'runtime diagnostic names ok' ] && [ ! -s "$tmp/stderr" ] || fail 'user diagnostic-name control failed'
	rm "$tmp/program"
	printf 'Runtime diagnostic policy: %s passed\n' "$backend"
done

# A selected older hosted runtime must fail before filters discard its
# unconditional diagnostic callees. Keep every build input physically frozen.
cp -R "$stdlib" "$tmp/legacy-stdlib"
perl -pi -e 's/runtimeLeakTrackingEnabled/runtimeOldLeakTrackingEnabled/g' "$tmp/legacy-stdlib/runtime/"*.meh
printf '@inc runtime\nfn main() int64 { ret 0 }\n' > "$tmp/legacy.meh"
if "$timeout" -k 5 90 "$compiler" build "$tmp/legacy.meh" --stdlib "$tmp/legacy-stdlib" --runtime auto --static-runtime --static-stdlib --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'legacy runtime was accepted in auto mode'; fi
grep -q 'selected runtime source does not support diagnostic build policy' "$tmp/build.log" || fail 'legacy runtime preflight diagnostic missing'
[ ! -e "$tmp/program" ] || fail 'legacy runtime rejection published an executable'
printf 'Runtime diagnostic policy: legacy source controls passed\n'
