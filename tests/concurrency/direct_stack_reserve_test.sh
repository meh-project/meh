#!/bin/sh
set -eu

root="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
compiler="${1:-mehc}"
stdlib="${2:-$root/stdlib}"
case "$compiler" in
	/*) ;;
	*/*) compiler="$PWD/$compiler" ;;
	*) compiler="$(command -v "$compiler" || true)" ;;
esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac

timeout="$(command -v gtimeout || command -v timeout || true)"
if [ ! -x "$compiler" ] || [ ! -d "$stdlib" ] || [ -z "$timeout" ]; then
	echo "direct stack reserve: compiler, stdlib and timeout are required" >&2
	exit 1
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-direct-stack-reserve.XXXXXX")"
cleanup()
{
	rc=$?
	trap - EXIT
	if [ "$rc" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "direct stack reserve: artifacts preserved in $tmp" >&2
	fi
	exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixture="$root/tests/concurrency/direct_stack_reserve.meh"
printf 'direct shallow stack RSS ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.leak"

fail()
{
	echo "direct stack reserve: $*" >&2
	for file in "$tmp"/*.build.log "$tmp"/*.stdout "$tmp"/*.stderr; do
		[ -f "$file" ] && { echo "--- $file" >&2; cat "$file" >&2; }
	done
	exit 1
}

for backend in darwin-arm64 llvm; do
	if ! env -u MEH_RUNTIME_LIB MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_BACKEND="${backend#darwin-arm64}" MEH_TRACE_PHASES=1 MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 120 "$compiler" build "$fixture" \
		-o "$tmp/$backend" --runtime full --stdlib "$stdlib" --static-runtime \
		--static-stdlib --force -v > "$tmp/$backend.build.log" 2>&1; then
		fail "$backend build failed"
	fi
	if [ "$backend" = darwin-arm64 ]; then
		grep -Eq '^MEH_PHASE END .* ok .* arm64-object$' "$tmp/$backend.build.log" || fail 'compiler did not emit a native object'
	fi
	if ! env -u MEH_ARENA -u MEH_ARENA_SIZE MEHPROCS=1 MEH_LEAK=1 \
		"$timeout" -k 3 30 "$tmp/$backend" > "$tmp/$backend.stdout" \
		2> "$tmp/$backend.stderr"; then
		fail "$backend run failed"
	fi
	cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" || fail "$backend stdout differed"
	delta="$(sed -n 's/^arena_peak_delta_bytes=//p' "$tmp/$backend.stderr")"
	case "$delta" in ''|*[!0-9]*) fail "$backend did not report a numeric arena RSS delta" ;; esac
	[ "$delta" -lt 16777216 ] || fail "$backend arena RSS delta was $delta bytes"
	sed '/^arena_peak_delta_bytes=/d' "$tmp/$backend.stderr" > "$tmp/$backend.leak"
	cmp -s "$tmp/expected.leak" "$tmp/$backend.leak" || fail "$backend reported a leak or unexpected stderr"
done

echo "direct stack reserve: ok"
