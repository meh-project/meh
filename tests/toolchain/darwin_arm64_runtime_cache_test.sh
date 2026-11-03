#!/bin/sh
set -eu

compiler=${1:?compiler path required}
stdlib=${2:?standard-library path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-runtime-cache.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=$(command -v timeout || command -v gtimeout)

fail()
{
	echo "darwin_arm64_runtime_cache_test: $*" >&2
	exit 1
}

[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || fail 'requires Darwin/arm64'
mkdir -p "$tmp/a" "$tmp/b" "$tmp/one" "$tmp/two" "$tmp/three" "$tmp/four" "$tmp/five" "$tmp/six"
cp -R "$stdlib" "$tmp/stdlib"
stdlib="$tmp/stdlib"
cat > "$tmp/a/main.meh" <<'EOF'
fn main()
{
	values = ["runtime", " cache"]
	if values[0] + values[1] != "runtime cache" { exit(1) }
	println("runtime cache ok")
}
EOF
cp "$tmp/a/main.meh" "$tmp/b/main.meh"
printf 'runtime cache ok\n' > "$tmp/expected"

build()
{
	local_source=$1
	local_output=$2
	local_log=$3
	shift 3
	MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" MEH_TRACE_PHASES=1 \
		"$timeout" -k 5 90 "$compiler" build "$local_source" -o "$local_output" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --force "$@" > "$local_log" 2>&1
}

run()
{
	"$timeout" -k 2 10 "$1" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stderr" >&2; fail 'fixture execution failed'; }
	cmp "$tmp/expected" "$tmp/stdout" || fail 'fixture stdout differs'
	[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; fail 'fixture wrote stderr'; }
}

# Concurrent cold callers must build one archive, then reuse it safely.
build "$tmp/a/main.meh" "$tmp/one/app" "$tmp/one.log" & first=$!
build "$tmp/b/main.meh" "$tmp/two/app" "$tmp/two.log" & second=$!
set +e
wait "$first"; first_status=$?
wait "$second"; second_status=$?
set -e
if [ "$first_status" -ne 0 ] || [ "$second_status" -ne 0 ]; then
	cat "$tmp/one.log" "$tmp/two.log" >&2
	fail 'concurrent cold builds failed'
fi
compiled=$(awk '/libmeh_runtime.a: compiling/ { n++ } END { print n + 0 }' "$tmp/one.log" "$tmp/two.log")
cached=$(awk '/libmeh_runtime.a: up to date \(cached\)/ { n++ } END { print n + 0 }' "$tmp/one.log" "$tmp/two.log")
[ "$compiled" -eq 1 ] && [ "$cached" -eq 1 ] || { cat "$tmp/one.log" "$tmp/two.log" >&2; fail 'cold callers did not share one archive'; }
run "$tmp/one/app"
run "$tmp/two/app"

# Library spans include analysis and cache validation on both cold and warm
# callers, with balanced nesting around the existing detailed phase records.
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
for log in "$tmp/one.log" "$tmp/two.log"; do
	[ "$(awk '$1 == "MEH_PHASE" && $2 == "END" && $5 == "ok" && $7 == "meh-library" { n++ } END { print n + 0 }' "$log")" -eq 1 ] || fail 'missing complete library timing span'
	awk -f "$MEH_BENCH_ROOT/selfhost/phase-summary.awk" "$log" > /dev/null || fail 'invalid library phase nesting'
done

build "$tmp/a/main.meh" "$tmp/three/app" "$tmp/three.log" || { cat "$tmp/three.log" >&2; fail 'warm build failed'; }
grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/three.log" || { cat "$tmp/three.log" >&2; fail 'changing output directory rebuilt the runtime'; }
run "$tmp/three/app"

# Configuration changes must have independent archives; switching back reuses
# the original one rather than overwriting it with a different configuration.
build "$tmp/a/main.meh" "$tmp/four/app" "$tmp/four.log" --opt=none || { cat "$tmp/four.log" >&2; fail 'changed optimisation build failed'; }
grep -Fq 'libmeh_runtime.a: compiling' "$tmp/four.log" || fail 'changed optimisation reused the original runtime'
run "$tmp/four/app"
build "$tmp/a/main.meh" "$tmp/five/app" "$tmp/five.log" || { cat "$tmp/five.log" >&2; fail 'restored optimisation build failed'; }
grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/five.log" || fail 'restored optimisation rebuilt the original runtime'
run "$tmp/five/app"

# Loaded Meh sources and resolved assembly inputs must both invalidate the
# static archive while its directory and build flags remain unchanged.
for input in host.meh asm/context_darwin_arm64.s; do
	printf '\n// Runtime cache invalidation probe.\n' >> "$stdlib/runtime/$input"
	log="$tmp/six/$(basename "$input").log"
	build "$tmp/a/main.meh" "$tmp/six/app" "$log" || { cat "$log" >&2; fail "$input: changed runtime input build failed"; }
	grep -Fq 'libmeh_runtime.a: compiling' "$log" || fail "$input: changed runtime input reused a stale archive"
	run "$tmp/six/app"
done
echo 'darwin_arm64_runtime_cache_test: ok'
