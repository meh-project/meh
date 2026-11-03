#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'darwin_arm64_runtime_lifecycle_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac
compiler=${1:?usage: darwin_arm64_runtime_lifecycle_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_runtime_lifecycle_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ]
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime-lifecycle.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'runtime lifecycle ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
cat > "$tmp/plain.meh" <<'EOF'
class Probe {}
fn main() int64 { value = new Probe; free(value); ret 0 }
EOF
cat > "$tmp/focused.meh" <<'EOF'
class Probe {}
fn main() { value = new Probe; free(value); println("focused runtime ok") }
EOF

check_output()
{
	if ! cmp -s "$1" "$tmp/stdout" || ! cmp -s "$tmp/expected.stderr" "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2
		exit 1
	fi
}

for backend in llvm darwin-arm64; do
	export MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend"
	if ! "$timeout" -k 5 90 "$compiler" build "$tmp/plain.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --runtime full --force -o "$tmp/plain-$backend" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; exit 1
	fi
	if ! MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/plain-$backend" > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
	fi
	: > "$tmp/empty.stdout"
	check_output "$tmp/empty.stdout"
	# The CLI selects focused leak hooks through BuildOptions, with no full
	# telemetry request. Bound the combined build/run command as well.
	if ! "$timeout" -k 5 90 "$compiler" run "$tmp/focused.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --leakcheck --quiet --force -o "$tmp/focused-$backend" \
		> "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
	fi
	printf 'focused runtime ok\n' > "$tmp/focused.stdout"
	check_output "$tmp/focused.stdout"
	if ! "$timeout" -k 5 90 "$compiler" build "$MEH_BENCH_ROOT/darwin-arm64/runtime-lifecycle.meh" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --runtime full --force \
		-o "$tmp/$backend" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; exit 1
	fi
	for workers in 1 4; do
		if ! MEHPROCS="$workers" MEH_LEAK=1 MEH_LIFECYCLE=available \
			"$timeout" -k 2 10 "$tmp/$backend" alpha beta > "$tmp/stdout" 2> "$tmp/stderr"; then
			cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
		fi
		check_output "$tmp/expected.stdout"
	done
	profile="$tmp/$backend.profile"
	trace="$tmp/$backend.trace"
	if ! MEHPROCS=1 MEH_LEAK=1 MEH_LIFECYCLE=available MEH_MEMORY_STATS=1 \
		MEH_PROFILE_OUTPUT="$profile" MEH_PROFILE_MAX_SAMPLES=1 MEH_PROFILE_INTERVAL_US=100 \
		MEH_CORO_TRACE_OUTPUT="$trace" MEH_CORO_TRACE_MAX_EVENTS=64 MEH_CORO_TRACE_SAMPLE_RATE=1 \
		"$timeout" -k 2 10 "$tmp/$backend" alpha beta > "$tmp/telemetry.stdout" 2> "$tmp/telemetry.stderr"; then
		cat "$tmp/telemetry.stdout" "$tmp/telemetry.stderr" >&2; exit 1
	fi
	if ! cmp -s "$tmp/expected.stdout" "$tmp/telemetry.stdout" ||
		! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/telemetry.stderr" ||
		! grep -Eq '^meh memory stats: raw_allocs=[0-9]+ raw_frees=[0-9]+ reuse_hits=[0-9]+ chunk_maps=[0-9]+ direct_maps=[0-9]+ direct_unmaps=[0-9]+ lock_acquires=[0-9]+ lock_retries=[0-9]+ retains=[0-9]+ releases=[0-9]+ destroys=[0-9]+$' "$tmp/telemetry.stderr"; then
		cat "$tmp/telemetry.stdout" "$tmp/telemetry.stderr" >&2; exit 1
	fi
	if ! grep -Fxq 'MEHPROFILE 3' "$profile" ||
		! awk '$1 == "samples" && $2 <= 1 { found=1 } END { exit !found }' "$profile"; then
		cat "$profile" >&2; exit 1
	fi
	if ! grep -Fxq 'MEHCOROTRACE 3' "$trace" ||
		! awk '$1 == "sampled" && $2 >= 1 { found=1 } END { exit !found }' "$trace" ||
		! grep -q '^event ' "$trace"; then
		cat "$trace" >&2; exit 1
	fi
	printf 'runtime lifecycle %s: full startup/shutdown, argv/environment and focused leak checking pass\n' "$backend"
done
