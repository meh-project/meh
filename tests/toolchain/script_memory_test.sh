#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-script-memory.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "script_memory: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

# A multi-megabyte fixture makes the former per-byte string copy quadratic
# enough to blow the time bound, while the linear interpreter finishes quickly.
fixture_lines=16384
awk -v lines="$fixture_lines" 'BEGIN { alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; for (i = 0; i < lines; i++) { line = ""; for (j = 0; j < 63; j++) line = line substr(alphabet, (i * 7 + j) % 64 + 1, 1); print line } }' >"$tmp/input.txt"

"$compiler" build "$MEH_BENCH_ROOT/script/probe.meh" --stdlib "$root/stdlib" -o "$tmp/probe" --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "compiled probe failed to build"
}

bound=$(command -v gtimeout || command -v timeout || true)
timeflag=""
if /usr/bin/time -l true >/dev/null 2>&1; then
	timeflag="-l"
elif /usr/bin/time -v true >/dev/null 2>&1; then
	timeflag="-v"
fi

# peek_rss prints the peak resident bytes recorded for the last run, or 0 when
# the host cannot report it.
peak_rss()
{
	if [ -z "$timeflag" ] || [ ! -f "$tmp/time.txt" ]; then
		echo 0
		return
	fi
	if [ "$timeflag" = "-l" ]; then
		awk '/maximum resident set size/{print $1}' "$tmp/time.txt"
	else
		awk -F': ' '/Maximum resident set size/{print $2 * 1024}' "$tmp/time.txt"
	fi
}

run_probe()
{
	# run_probe <outfile> <command...>
	outfile=$1
	shift
	if [ -n "$bound" ] && [ -n "$timeflag" ]; then
		/usr/bin/time "$timeflag" -o "$tmp/time.txt" "$bound" 60 "$@" >"$outfile" 2>"$tmp/stderr.txt"
	elif [ -n "$timeflag" ]; then
		/usr/bin/time "$timeflag" -o "$tmp/time.txt" "$@" >"$outfile" 2>"$tmp/stderr.txt"
	elif [ -n "$bound" ]; then
		"$bound" 60 "$@" >"$outfile" 2>"$tmp/stderr.txt"
	else
		"$@" >"$outfile" 2>"$tmp/stderr.txt"
	fi
}

ceiling=$((1024 * 1024 * 1024))
modes="read lines scan byteat reader"
for mode in $modes; do
	run_probe "$tmp/interpreted.out" env SCRIPT_BENCH_MODE="$mode" SCRIPT_BENCH_INPUT="$tmp/input.txt" \
		"$compiler" script --stdlib "$root/stdlib" "$MEH_BENCH_ROOT/script/probe.meh" || {
		cat "$tmp/stderr.txt" >&2
		fail "interpreted $mode failed"
	}
	rss=$(peak_rss)
	if [ "$rss" -gt "$ceiling" ]; then
		fail "interpreted $mode peaked at $rss bytes (limit $ceiling)"
	fi
	run_probe "$tmp/compiled.out" env SCRIPT_BENCH_MODE="$mode" SCRIPT_BENCH_INPUT="$tmp/input.txt" "$tmp/probe" || {
		cat "$tmp/stderr.txt" >&2
		fail "compiled $mode failed"
	}
	cmp -s "$tmp/interpreted.out" "$tmp/compiled.out" || {
		echo "--- interpreted ---" >&2
		cat "$tmp/interpreted.out" >&2
		echo "--- compiled ---" >&2
		cat "$tmp/compiled.out" >&2
		fail "$mode output differs between interpreter and compiler"
	}
	echo "script_memory: $mode ok (${rss} bytes peak)"
done

echo "script memory: ok"
