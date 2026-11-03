#!/usr/bin/env bash
# Exercise the real private helper with guarded output and a guarded history ring.
set -euo pipefail
compiler=${1:?compiler path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-stream-short-copy.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$work"; else echo "short stream copy artefacts: $work" >&2; fi
}
trap cleanup EXIT
cp -R "$stdlib" "$work/stdlib"
cat > "$work/stdlib/gzip/short_copy_probe.meh" <<'MEH'
@mod gzip

fn StreamShortCopyProbe(window:uint64, dst:uint64, start:int64, amount:int64, distance:int64)
{
	gzipInflateShortMatch(window, dst, start, amount, distance)
}
MEH
cp "$root/tests/gzip/guard.c" "$root/tests/gzip/stream_window_guard.c" "$work/"
cp "$root/tests/gzip/stream_short_copy.meh" "$work/main.meh"
ruby - "$work/main.meh" > "$work/coroutine.meh" <<'RUBY'
source = File.read(ARGV.fetch(0))
abort 'main missing' unless source.include?('fn main()')
puts source.sub('fn main()', 'fn runChecks()')
puts "\nfn main() { task = co runChecks(); wait(task) }"
RUBY
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in native llvm native-co; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	source="$work/main.meh"; if [[ $backend == native-co ]]; then source="$work/coroutine.meh"; fi
	if ! MEH_BACKEND=$selected MEH_CACHE_DIR="$work/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$source" --stdlib "$work/stdlib" --runtime full \
		--static-runtime --static-stdlib --opt=balanced --force -o "$work/$backend" > "$work/$backend.build.log" 2>&1; then
		cat "$work/$backend.build.log" >&2; exit 1
	fi
	if ! MEH_LEAK=1 MEHPROCS=1 "$timeout_bin" -k 5 120 "$work/$backend" > "$work/$backend.stdout" 2> "$work/$backend.stderr"; then
		cat "$work/$backend.stdout" "$work/$backend.stderr" >&2
		exit 1
	fi
	printf 'short stream copy: 14504 guarded output and history cases passed\n' | cmp - "$work/$backend.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$work/$backend.stderr"
	cat "$work/$backend.stdout"
done
