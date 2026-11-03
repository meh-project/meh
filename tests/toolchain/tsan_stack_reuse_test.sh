#!/bin/sh
set -eu

compiler=${1:?usage: tsan_stack_reuse_test.sh COMPILER STDLIB}
stdlib=${2:?usage: tsan_stack_reuse_test.sh COMPILER STDLIB}
tsan_backend=${TSAN_BACKEND:-${3:-llvm}}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$tsan_backend" in
	llvm|darwin-arm64) ;;
	*) echo "tsan_stack_reuse_test: backend must be llvm or darwin-arm64" >&2; exit 2 ;;
esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
tsan_options=halt_on_error=1:abort_on_error=0:exitcode=66
if [ "$tsan_backend" = darwin-arm64 ]; then
	symbolizer=$(command -v llvm-symbolizer || true)
	if [ -z "$symbolizer" ]; then
		echo "tsan_stack_reuse_test: direct backend requires llvm-symbolizer for source-line race frames" >&2
		exit 1
	fi
	tsan_options="$tsan_options:external_symbolizer_path=$symbolizer"
fi
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/tsan_stack_reuse"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-tsan-stack-reuse.XXXXXX")
if [ "${KEEP_TEMP:-0}" = 1 ]; then
	echo "tsan_stack_reuse_test: preserving $tmp" >&2
else
	trap 'rm -rf "$tmp"' EXIT
fi
trap 'exit 1' HUP INT TERM

fail()
{
	echo "tsan_stack_reuse_test: $*" >&2
	exit 1
}

build()
{
	name=$1
	backend=$2
	source=$3
	build_workers=$4
	shift 4
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$name" \
		"$timeout" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --sanitize=thread --debug-info \
		--workers="$build_workers" --force -o "$tmp/$name" "$@" \
		>"$tmp/$name.build.log" 2>&1; then
		cat "$tmp/$name.build.log" >&2
		fail "$name build failed"
	fi
}

run_ok()
{
	name=$1
	shift
	if TSAN_OPTIONS="$tsan_options" \
		"$timeout" -k 2 10 "$@" >"$tmp/$name.stdout" 2>"$tmp/$name.stderr"; then
		:
	else
		rc=$?
		cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
		fail "$name exited $rc"
	fi
}

run_race()
{
	run_name=$1
	shift
	if TSAN_OPTIONS="$tsan_options" \
		"$timeout" -k 2 10 "$@" >"$tmp/$run_name.stdout" 2>"$tmp/$run_name.stderr"; then
		cat "$tmp/$run_name.stdout" "$tmp/$run_name.stderr" >&2
		fail "$run_name unexpectedly passed"
	else
		rc=$?
	fi
	[ "$rc" -eq 66 ] || {
		cat "$tmp/$run_name.stdout" "$tmp/$run_name.stderr" >&2
		fail "$run_name exited $rc instead of TSan's configured 66"
	}
	grep -qi 'ThreadSanitizer.*data race' "$tmp/$run_name.stderr" || {
		cat "$tmp/$run_name.stderr" >&2
		fail "$run_name did not report a data race"
	}
}

printf '4000\n' > "$tmp/counter.expected"
for workers in 1 4; do
	name="protected-$tsan_backend-$workers"
	build "$name" "$tsan_backend" "$fixture/protected_counter/main.meh" "$workers"
	run_ok "$name" "$tmp/$name"
	cmp "$tmp/counter.expected" "$tmp/$name.stdout" || fail "$name output differs"
	[ ! -s "$tmp/$name.stderr" ] || {
		cat "$tmp/$name.stderr" >&2
		fail "$name wrote unexpected diagnostics"
	}
done

name="intentional-race-$tsan_backend"
dir="$tmp/racy-$tsan_backend"
mkdir -p "$dir"
cp "$root/tests/toolchain/race_meh.meh" "$dir/main.meh"
build "$name" "$tsan_backend" "$dir/main.meh" 4
run_race "$name" "$tmp/$name"
if [ "$tsan_backend" = llvm ]; then
	grep -q 'mehfn.raceWriter' "$tmp/$name.stderr" || fail "$name report lacks raceWriter frame"
else
	grep -q 'main.meh:12' "$tmp/$name.stderr" || fail "$name report lacks main.meh:12 source frame"
fi

name="yield-race-$tsan_backend"
build "$name" "$tsan_backend" "$fixture/yield_race/main.meh" 1
for repeat in 1 2 3; do
	run_name="$name-$repeat"
	run_race "$run_name" "$tmp/$name"
	if [ "$tsan_backend" = llvm ]; then
		grep -q 'mehfn.writeShared' "$tmp/$run_name.stderr" || \
			fail "$run_name report lacks writeShared frame"
	else
		grep -q 'main.meh:18' "$tmp/$run_name.stderr" || \
			fail "$run_name report lacks main.meh:18 source frame"
	fi
	grep -Eqi 'Write of size 8 at 0x[0-9a-f]+' "$tmp/$run_name.stderr" || \
		fail "$run_name report lacks first access address"
	grep -Eqi 'Previous read of size 8 at 0x[0-9a-f]+' "$tmp/$run_name.stderr" || \
		fail "$run_name report lacks previous read address"
	write_addr=$(sed -nE 's/.*Write of size 8 at (0x[0-9a-f]+).*/\1/ip' "$tmp/$run_name.stderr" | head -1)
	read_addr=$(sed -nE 's/.*Previous read of size 8 at (0x[0-9a-f]+).*/\1/ip' "$tmp/$run_name.stderr" | head -1)
	[ -n "$write_addr" ] && [ "$write_addr" = "$read_addr" ] || \
		fail "$run_name accesses did not identify the same SharedValue address"
done

name="stack-growth-$tsan_backend"
build "$name" "$tsan_backend" "$fixture/stack_growth/main.meh" 1
# macOS sh exports assignments to functions beyond their call. Keep the
# constrained runtime stack out of subsequent compiler builds.
(MEH_STACK_SIZE=4096 MEH_STACK_LIMIT=16777216 run_ok "$name" "$tmp/$name")
printf '500501\n' > "$tmp/growth.expected"
cmp "$tmp/growth.expected" "$tmp/$name.stdout" || fail "$name output differs"
[ ! -s "$tmp/$name.stderr" ] || fail "$name wrote unexpected diagnostics"

name="reuse-stress-$tsan_backend"
build "$name" "$tsan_backend" "$fixture/reuse_stress/main.meh" 1
if MEH_LEAK=1 TSAN_OPTIONS="$tsan_options" \
	"$timeout" -k 2 10 "$tmp/$name" \
	>"$tmp/$name.stdout" 2>"$tmp/$name.stderr"; then
	:
else
	rc=$?
	cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
	fail "$name run failed with status $rc"
fi
printf '100000\n' > "$tmp/stress.expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks.expected"
cmp "$tmp/stress.expected" "$tmp/$name.stdout" || fail "$name output differs"
cmp "$tmp/leaks.expected" "$tmp/$name.stderr" || {
	cat "$tmp/$name.stderr" >&2
	fail "$name did not report zero leaks"
}
cat > "$tmp/plain.meh" <<'EOF'
fn main()
{
	println("plain runtime ok")
}
EOF
for backend in llvm darwin-arm64; do
	name="plain-$backend"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$name" \
		"$timeout" -k 5 90 "$compiler" build "$tmp/plain.meh" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		--force -o "$tmp/$name" >"$tmp/$name.build.log" 2>&1; then
		cat "$tmp/$name.build.log" >&2
		fail "$name build failed"
	fi
	nm "$tmp/$name" > "$tmp/$name.symbols" || fail "could not inspect $name symbols"
	if grep -Eiq '__tsan|_mmap([[:space:]]|$)|_munmap([[:space:]]|$)' "$tmp/$name.symbols"; then
		cat "$tmp/$name.symbols" >&2
		fail "$name retained TSan or dormant libc mapping references"
	fi
	if "$timeout" -k 2 10 "$tmp/$name" >"$tmp/$name.stdout" 2>"$tmp/$name.stderr"; then
		:
	else
		rc=$?
		cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
		fail "$name run failed with status $rc"
	fi
	printf 'plain runtime ok\n' > "$tmp/plain.expected"
	cmp "$tmp/plain.expected" "$tmp/$name.stdout" || fail "$name output differs"
	[ ! -s "$tmp/$name.stderr" ] || fail "$name wrote unexpected diagnostics"
done

echo "tsan_stack_reuse_test: $tsan_backend private stack mapping, reuse, growth and race controls passed"
