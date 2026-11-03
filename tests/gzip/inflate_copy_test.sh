#!/usr/bin/env bash
# Exercise the real private helper through a test-only trusted stdlib wrapper.
set -euo pipefail
compiler=${1:?compiler path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
stdlib=${2:-$root/stdlib}
work=$(mktemp -d /tmp/meh-inflate-copy.XXXXXX)
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$work"; else echo "inflate copy artefacts: $work" >&2; fi
}
trap cleanup EXIT
cp -R "$stdlib" "$work/stdlib"
cat > "$work/stdlib/deflate/copy_probe.meh" <<'MEH'
@mod deflate

fn InflateCopyProbe(items:uint64, start:int64, length:int64, distance:int64)
{
	InflateCopyMatch(items, start, length, distance)
}
MEH
cp "$root/tests/gzip/guard.c" "$work/guard.c"
cp "$root/tests/gzip/inflate_copy.meh" "$work/main.meh"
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
	printf 'inflate copy: 17949 guarded and full-window cases passed\n' | cmp - "$work/$backend.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$work/$backend.stderr"
	cat "$work/$backend.stdout"
done
