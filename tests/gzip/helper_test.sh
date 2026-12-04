#!/usr/bin/env bash
# Build compatible helpers together; execute every case in its own process.
set -euo pipefail
compiler=${1:?compiler path required}
group=${2:?helper case or group required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
stdlib=${3:-$root/stdlib}
case $group in
	matchers) cases=(quick_match match_length match_insert) ;;
	copies) cases=(inflate_copy stream_short_copy) ;;
	quick_match|match_length|match_insert|inflate_copy|stream_short_copy) cases=("$group") ;;
	*) echo "unknown gzip helper: $group" >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-gzip-helper.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$work"; else echo "gzip helper [$group] artefacts: $work" >&2; fi
}
trap cleanup EXIT
backends=(native llvm)
case $group in
	copies|inflate_copy|stream_short_copy)
		backends+=(native-co)
		cp -R "$stdlib" "$work/stdlib"
		stdlib="$work/stdlib"
		for name in "${cases[@]}"; do
			case $name in
				inflate_copy)
					cat > "$stdlib/compress/deflate/copy_probe.meh" <<'MEH'
@mod deflate

fn InflateCopyProbe(items:uint64, start:int64, length:int64, distance:int64)
{
	InflateCopyMatch(items, start, length, distance)
}
MEH
					;;
				stream_short_copy)
					cat > "$stdlib/compress/deflate/short_copy_probe.meh" <<'MEH'
@mod deflate

fn StreamShortCopyProbe(window:uint64, dst:uint64, start:int64, amount:int64, distance:int64)
{
	deflateInflateShortMatch(window, dst, start, amount, distance)
}
MEH
					;;
			esac
		done
		;;
esac
cp "$root/tests/gzip/guard.c" "$root/tests/gzip/stream_window_guard.c" "$work/"
ruby "$root/tests/gzip/helper_program.rb" "$root" "$stdlib" "${cases[@]}" > "$work/main.meh"
ruby -e 'puts File.read(ARGV.fetch(0)).sub("fn main() { runChecks() }", "fn main() { task = co runChecks(); wait(task) }")' \
	"$work/main.meh" > "$work/coroutine.meh"
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in "${backends[@]}"; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	source="$work/main.meh"; if [[ $backend == native-co ]]; then source="$work/coroutine.meh"; fi
	if ! MEH_BACKEND=$selected MEH_CACHE_DIR="$work/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$source" --stdlib "$stdlib" --runtime full \
		--static-runtime --static-stdlib --opt=balanced --force -o "$work/$backend" > "$work/$backend.build.log" 2>&1; then
		cat "$work/$backend.build.log" >&2; exit 1
	fi
	for name in "${cases[@]}"; do
		case $name in
			quick_match|match_length) "$timeout_bin" -k 5 60 "$work/$backend" "$name"; continue ;;
			match_insert) expected='match insert: 3072 guarded ranges and complete tables passed' ;;
			inflate_copy) expected='inflate copy: 17949 guarded and full-window cases passed' ;;
			stream_short_copy) expected='short stream copy: 14504 guarded output and history cases passed' ;;
		esac
		# Only the copy cases constrain worker count, as in their individual suites.
		if ! (
			if [[ $name != match_insert ]]; then export MEHPROCS=1; fi
			MEH_LEAK=1 "$timeout_bin" -k 5 120 "$work/$backend" "$name"
		) > "$work/$backend.$name.stdout" 2> "$work/$backend.$name.stderr"; then
			cat "$work/$backend.$name.stdout" "$work/$backend.$name.stderr" >&2; exit 1
		fi
		printf '%s\n' "$expected" | cmp - "$work/$backend.$name.stdout"
		printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$work/$backend.$name.stderr"
		cat "$work/$backend.$name.stdout"
	done
done
