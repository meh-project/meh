#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_interface_tuple_generic_call_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_interface_tuple_generic_call_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) ;;
	*) echo 'darwin_arm64_interface_tuple_generic_call_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_interface_tuple_generic_call_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture="$MEH_BENCH_ROOT/darwin-arm64/interface_pair_generic_call.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-tuple-generic-call.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'interface pair generic calls ok: 4\n' > "$tmp/expected.stdout"
printf 'interface pair generic calls stderr ok\nmeh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in llvm darwin-arm64; do
	for mode in normal address; do
		flags='--runtime full --static-runtime --static-stdlib --force'
		if [ "$mode" = address ]; then flags="$flags --sanitize=address"; fi
		binary="$tmp/$backend-$mode"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$mode" \
			"$timeout" -k 5 180 "$compiler" build "$fixture" --stdlib "$stdlib" $flags \
			-o "$binary" > "$tmp/$backend-$mode.build.log" 2>&1; then
			cat "$tmp/$backend-$mode.build.log" >&2
			echo "darwin_arm64_interface_tuple_generic_call_test: $backend $mode build failed" >&2
			exit 1
		fi
		if ! MEH_LEAK=1 "$timeout" -k 2 20 "$binary" \
			> "$tmp/$backend-$mode.stdout" 2> "$tmp/$backend-$mode.stderr"; then
			cat "$tmp/$backend-$mode.stdout" "$tmp/$backend-$mode.stderr" >&2
			echo "darwin_arm64_interface_tuple_generic_call_test: $backend $mode run failed" >&2
			exit 1
		fi
		if ! cmp -s "$tmp/expected.stdout" "$tmp/$backend-$mode.stdout" || \
			! cmp -s "$tmp/expected.stderr" "$tmp/$backend-$mode.stderr"; then
			cat "$tmp/$backend-$mode.stdout" "$tmp/$backend-$mode.stderr" >&2
			echo "darwin_arm64_interface_tuple_generic_call_test: $backend $mode output or leak report differed" >&2
			exit 1
		fi
	done
done

cat > "$tmp/manual.meh" <<'SOURCE'
interface ManualPairReader { fn read() int64 }
class ManualPairSource { fn read() int64 { ret 9 } }
fn manualPairSource() ManualPairReader { ret new ManualPairSource }
@manual
fn readManualPair[T](pair:T) int64
{
	marker, reader = pair
	ret marker + reader.read()
}
fn main()
{
	println(readManualPair((int64(7), manualPairSource())))
}
SOURCE
printf '16\n' > "$tmp/manual.expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/manual.expected.stderr"
for backend in llvm darwin-arm64; do
	for mode in normal address; do
		flags='--runtime full --static-runtime --static-stdlib --force'
		if [ "$mode" = address ]; then flags="$flags --sanitize=address"; fi
		binary="$tmp/manual-$backend-$mode"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/manual-cache-$backend-$mode" \
			"$timeout" -k 5 180 "$compiler" build "$tmp/manual.meh" --stdlib "$stdlib" $flags \
			-o "$binary" > "$tmp/manual-$backend-$mode.build.log" 2>&1; then
			cat "$tmp/manual-$backend-$mode.build.log" >&2
			echo "darwin_arm64_interface_tuple_generic_call_test: manual borrowed tuple $backend $mode build failed" >&2
			exit 1
		fi
		if ! MEH_LEAK=1 "$timeout" -k 2 20 "$binary" \
			> "$tmp/manual-$backend-$mode.stdout" 2> "$tmp/manual-$backend-$mode.stderr"; then
			cat "$tmp/manual-$backend-$mode.stdout" "$tmp/manual-$backend-$mode.stderr" >&2
			echo "darwin_arm64_interface_tuple_generic_call_test: manual borrowed tuple $backend $mode run failed" >&2
			exit 1
		fi
		if ! cmp -s "$tmp/manual.expected.stdout" "$tmp/manual-$backend-$mode.stdout" || \
			! cmp -s "$tmp/manual.expected.stderr" "$tmp/manual-$backend-$mode.stderr"; then
			cat "$tmp/manual-$backend-$mode.stdout" "$tmp/manual-$backend-$mode.stderr" >&2
			echo "darwin_arm64_interface_tuple_generic_call_test: manual borrowed tuple $backend $mode output or leak report differed" >&2
			exit 1
		fi
	done
done

echo 'darwin_arm64_interface_tuple_generic_call_test: synchronous and manual borrowed generic interface tuples pass on LLVM/direct with exact output and zero leaks in normal/ASan modes'
