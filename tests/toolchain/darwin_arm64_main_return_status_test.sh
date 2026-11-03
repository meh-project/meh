#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_main_return_status_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_main_return_status_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_main_return_status_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

tmp=$(mktemp -d /tmp/meh-main-return-status.XXXXXX)
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "darwin_arm64_main_return_status_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "darwin_arm64_main_return_status_test: $*" >&2
	exit 1
}

printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.leak.stderr"
: > "$tmp/empty"

for value in 7 257 -1 0; do
	cat > "$tmp/return-$value.meh" <<SOURCE
fn main() int64 { ret $value }
SOURCE
	case "$value" in
		257) expected_status=1 ;;
		-1) expected_status=255 ;;
		*) expected_status=$value ;;
	esac
	printf '%s\n' "$expected_status" > "$tmp/return-$value.expected-status"
done
cat > "$tmp/return-7-full.meh" <<'SOURCE'
fn main() int64 { ret 7 }
SOURCE
cat > "$tmp/void-main.meh" <<'SOURCE'
fn main() { println("void main status ok") }
SOURCE
printf 'void main status ok\n' > "$tmp/void-main.expected.stdout"
cat > "$tmp/top-level.meh" <<'SOURCE'
println("top-level status ok")
SOURCE
printf 'top-level status ok\n' > "$tmp/top-level.expected.stdout"

cat > "$tmp/deferred-cleanup.meh" <<'SOURCE'
mut cleanupDeaths:int64
mut cleanupOrder:int64
class CleanupOwner
{
	id:int64
	fn init(id:int64) { self.id = id }
	fn deinit() { cleanupDeaths += 1; cleanupOrder = cleanupOrder * 10 + self.id }
}
fn returnCleanupChoice(choice:int64) string
{
	owner = new CleanupOwner(1)
	value = "value " + choice.str()
	defer { cleanupOrder = cleanupOrder * 10 + 9 }
	if choice < 0 { ret value }
	if choice == 0 { ret value + " zero" }
	if choice == 1 { ret value + " one" }
	ret value + owner.id.str()
}
fn returnCleanupPool(choice:int64) int64
{
	owner = new CleanupOwner(1)
	if choice < 0 { ret owner.id }
	pool
	{
		pooled = new CleanupOwner(2)
		if choice == 0 { ret owner.id + pooled.id }
		pool
		{
			nested = new CleanupOwner(3)
			if choice == 1 { ret owner.id + pooled.id + nested.id }
			if choice == 2 { ret owner.id + pooled.id + nested.id }
		}
		ret owner.id + pooled.id
	}
}
class ReturnStatusProbe
{
	fn deinit() { println("deferred cleanup ran") }
}
fn main() int64
{
	for choice = [-1, 0, 1, 2, 3]
	{
		cleanupDeaths = 0; cleanupOrder = 0
		value = returnCleanupChoice(choice)
		expected = "value " + choice.str()
		if choice == 0 { expected += " zero" }
		else if choice == 1 { expected += " one" }
		else if choice > 1 { expected += "1" }
		if value != expected or cleanupDeaths != 1 or cleanupOrder != 91 { ret 101 }
		cleanupDeaths = 0; cleanupOrder = 0
		result = returnCleanupPool(choice)
		expectedResult:int64 = 3
		expectedDeaths:int64 = 3
		if choice < 0 { expectedResult = 1; expectedDeaths = 1 }
		else if choice == 0 { expectedDeaths = 2 }
		else if choice < 3 { expectedResult = 6 }
		if result != expectedResult or cleanupDeaths != expectedDeaths { ret 102 }
	}
	probe = new ReturnStatusProbe
	defer free(probe)
	ret 7
}
SOURCE
printf 'deferred cleanup ran\n' > "$tmp/deferred-cleanup.expected.stdout"

cat > "$tmp/coroutine-int-main.meh" <<'SOURCE'
fn returnStatusChild() { println("integer main child completed") }
fn main() int64
{
	task = co returnStatusChild()
	wait(task)
	ret 23
}
SOURCE
printf 'integer main child completed\n' > "$tmp/coroutine-int-main.expected.stdout"
cat > "$tmp/coroutine-void-main.meh" <<'SOURCE'
fn returnStatusVoidChild() { println("void main child completed") }
fn main()
{
	task = co returnStatusVoidChild()
	wait(task)
	println("void coroutine main completed")
}
SOURCE
printf 'void main child completed\nvoid coroutine main completed\n' > "$tmp/coroutine-void-main.expected.stdout"
cat > "$tmp/coroutine-early-return.meh" <<'SOURCE'
fn returnStatusEarlyChild() { sleep(20); println("early return child completed") }
fn main() int64
{
	task = co returnStatusEarlyChild()
	if true
	{
		ret 31
	}
	ret 99
}
SOURCE
printf 'early return child completed\n' > "$tmp/coroutine-early-return.expected.stdout"

build_and_check()
{
	backend=$1
	name=$2
	runtime=$3
	expected_status=$4
	expected_stdout=$5
	expected_stderr=$6
	workers=$7
	leak=$8
	executable="$tmp/$backend-$name"
	build_log="$tmp/$backend-$name.build.log"
	# Worker rows run the same image under different scheduler settings.
	# The temporary directory is fresh, so reuse only this case's own build.
	if [ ! -x "$executable" ]; then
		set --
		if [ "$name" = deferred-cleanup ]; then set -- --strip=never; fi
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
			"$timeout" -k 5 60 "$compiler" build "$tmp/$name.meh" -o "$executable" \
			--stdlib "$stdlib" --runtime "$runtime" --static-runtime --static-stdlib --force "$@" \
			> "$build_log" 2>&1; then
			cat "$build_log" >&2
			fail "$backend $name build failed"
		fi
	fi
	if [ "$workers" != none ]; then
		if [ "$leak" = yes ]; then
			if MEHPROCS="$workers" MEH_LEAK=1 "$timeout" -k 5 15 "$executable" \
				> "$executable.stdout" 2> "$executable.stderr"; then run_status=0; else run_status=$?; fi
		else
			if MEHPROCS="$workers" "$timeout" -k 5 15 "$executable" \
				> "$executable.stdout" 2> "$executable.stderr"; then run_status=0; else run_status=$?; fi
		fi
	else
		if [ "$leak" = yes ]; then
			if env -u MEHPROCS MEH_LEAK=1 "$timeout" -k 5 15 "$executable" \
				> "$executable.stdout" 2> "$executable.stderr"; then run_status=0; else run_status=$?; fi
		else
			if env -u MEHPROCS "$timeout" -k 5 15 "$executable" \
				> "$executable.stdout" 2> "$executable.stderr"; then run_status=0; else run_status=$?; fi
		fi
	fi
	printf '%s\n' "$run_status" > "$executable.status"
	printf '%s\n' "$expected_status" > "$executable.expected-status"
	if ! cmp -s "$executable.expected-status" "$executable.status" ||
		! cmp -s "$expected_stdout" "$executable.stdout" ||
		! cmp -s "$expected_stderr" "$executable.stderr"; then
		cat "$executable.stdout" "$executable.stderr" >&2
		echo "expected status $(cat "$executable.expected-status"), got $(cat "$executable.status")" >&2
		fail "$backend $name output, stderr or status differs"
	fi
}

for backend in llvm darwin-arm64; do
	for value in 7 257 -1 0; do
		build_and_check "$backend" "return-$value" auto "$(cat "$tmp/return-$value.expected-status")" "$tmp/empty" "$tmp/empty" none no
	done
	build_and_check "$backend" return-7-full full 7 "$tmp/empty" "$tmp/empty" none no
	build_and_check "$backend" void-main auto 0 "$tmp/void-main.expected.stdout" "$tmp/empty" none no
	build_and_check "$backend" top-level auto 0 "$tmp/top-level.expected.stdout" "$tmp/empty" none no
	build_and_check "$backend" deferred-cleanup full 7 "$tmp/deferred-cleanup.expected.stdout" "$tmp/expected.leak.stderr" none yes
	for workers in 1 4; do
		build_and_check "$backend" coroutine-int-main full 23 "$tmp/coroutine-int-main.expected.stdout" "$tmp/empty" "$workers" no
		build_and_check "$backend" coroutine-void-main full 0 "$tmp/coroutine-void-main.expected.stdout" "$tmp/empty" "$workers" no
		build_and_check "$backend" coroutine-early-return full 31 "$tmp/coroutine-early-return.expected.stdout" "$tmp/empty" "$workers" no
	done
done

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
"$objdump" --disassemble-symbols=_returnCleanupChoice "$tmp/darwin-arm64-deferred-cleanup" > "$tmp/return-cleanup.s"
returns=$(awk '/[[:space:]]ret([[:space:]]|$)/ { count++ } END { print count+0 }' "$tmp/return-cleanup.s")
case "${MEH_ARM64_PIPELINE:-neon}" in
	legacy) [ "$returns" -ge 3 ] || fail 'legacy return cleanup control disappeared' ;;
	*) [ "$returns" -eq 1 ] || fail "expected one shared cleanup return, got $returns" ;;
esac

echo 'darwin_arm64_main_return_status_test: integer, void, top-level, deferred cleanup and coroutine main statuses match both backends'
