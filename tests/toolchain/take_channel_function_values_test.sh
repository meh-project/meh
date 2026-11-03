#!/bin/sh
set -eu

compiler=${1:?usage: take_channel_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_channel_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_channel_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/take_channel_function_values/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-channel-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "take_channel_function_values_test: $*" >&2
	exit 1
}

printf 'channel callback ownership ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-positive" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" \
			-o "$tmp/$backend" --stdlib "$stdlib" --runtime full \
			--static-runtime --static-stdlib --force \
			> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		fail "$backend positive build failed"
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" \
		> "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	[ "$rc" -eq 0 ] || {
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		fail "$backend executable exited with status $rc"
	}
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		fail "$backend stdout differs"
	fi
	if ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		fail "$backend leak report differs"
	fi

	for mode in typed inferred borrowed; do
		negative="$tmp/$backend-$mode.meh"
		cat > "$negative" <<'MEH'
fn channelCallbackDiscard(value:take chan[int64]) { close(value); free(value) }
MEH
		case "$mode" in
			typed)
				cat >> "$negative" <<'MEH'
fn main()
{
	callback:fn (value:take chan[int64]) = channelCallbackDiscard
	source = new(chan[int64], 1)
	callback(source)
	source <- 7
}
MEH
				line=$(awk '/source <- 7/ { print NR; exit }' "$negative")
				diagnostic="use of moved value 'source'"
				;;
			inferred)
				cat >> "$negative" <<'MEH'
fn main()
{
	callback = channelCallbackDiscard
	source = new(chan[int64], 1)
	callback(source)
	source <- 7
}
MEH
				line=$(awk '/source <- 7/ { print NR; exit }' "$negative")
				diagnostic="use of moved value 'source'"
				;;
			borrowed)
				cat >> "$negative" <<'MEH'
fn invalid(source:borrow[chan[int64]])
{
	callback:fn (value:take chan[int64]) = channelCallbackDiscard
	callback(source)
}
fn main() { source = new(chan[int64], 1); invalid(source) }
MEH
				line=$(awk '/callback\(source\)/ { print NR; exit }' "$negative")
				diagnostic="cannot transfer borrowed value 'source'"
				;;
		esac
		set +e
		MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 \
			MEH_CACHE_DIR="$tmp/cache-$backend-negative-$mode" \
			"$timeout" -k 5 60 "$compiler" build "$negative" \
			-o "$tmp/$backend-$mode.o" --stdlib "$stdlib" --force \
			> "$tmp/$backend-$mode.log" 2>&1
		rc=$?
		set -e
		if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
			[ -e "$tmp/$backend-$mode.o" ] ||
			! grep -Fq "$negative:$line:" "$tmp/$backend-$mode.log" ||
			! grep -Fq "$diagnostic" "$tmp/$backend-$mode.log"; then
			cat "$tmp/$backend-$mode.log" >&2
			fail "$backend did not reject $mode callback ownership misuse at line $line"
		fi
	done
done

if [ "$backends" = 'darwin-arm64 llvm' ]; then
	for suffix in stdout stderr; do
		if ! cmp "$tmp/darwin-arm64.$suffix" "$tmp/llvm.$suffix"; then
			diff -u "$tmp/darwin-arm64.$suffix" "$tmp/llvm.$suffix" >&2 || true
			fail "direct and LLVM $suffix differ"
		fi
	done
fi

echo 'take_channel_function_values_test: callback transfer, borrow and cleanup pass'
