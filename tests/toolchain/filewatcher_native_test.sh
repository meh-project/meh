#!/bin/sh
# Real vnode resources plus deterministic registration/deadline failure cases.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
case $(uname -s) in Darwin|FreeBSD|NetBSD|OpenBSD) ;; *) echo 'filewatcher vnode fixture requires a kqueue host'; exit 0 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-filewatcher-native.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir "$work/stdlib" "$work/stdlib/filewatcher"
for entry in "$root"/stdlib/*; do
	[ "$(basename "$entry")" = filewatcher ] || ln -s "$entry" "$work/stdlib/"
done
cp "$root"/stdlib/filewatcher/*.meh "$work/stdlib/filewatcher/"
cp "$root/tests/toolchain/fixtures/filewatcher/native.meh" "$work/stdlib/filewatcher/native_fixture.meh"
cp "$root/tests/toolchain/fixtures/filewatcher/inotify.meh" "$work/stdlib/filewatcher/inotify_fixture.meh"
cp "$root/tests/toolchain/fixtures/filewatcher/main.meh" "$work/main.meh"
ruby - "$work/stdlib/filewatcher" <<'RUBY'
base = ARGV.fetch(0)
p = base + '/kqueue.meh'
s = File.read(p).sub('fn fwOpenVnode(', 'fn fwFixtureRealOpen(')
 .sub('fn fwKqueueChange(', 'fn fwFixtureRealChange(')
 .sub('fn fwKqueuePoll(', 'fn fwFixtureRealPoll(')
File.write(p, s)
p = base + '/state.meh'
File.write(p, File.read(p).gsub('runtimeMonotonic()', 'fwFixtureNow()'))
p = base + '/inotify.meh'
File.write(p, File.read(p).gsub(/\bsyscall\(/, 'fwFixtureInotifySyscall('))
RUBY
(
	cd "$work"
	CC="$work/no-c-compiler" CXX="$work/no-cxx-compiler" MEHPROCS=1 MEH_CACHE_DIR="$work/cache" \
		"$compiler" run "$work/main.meh" --stdlib "$work/stdlib" --runtime full \
		--static-runtime --static-stdlib --leakcheck -o "$work/check"
) >"$work/check.log" 2>&1 || { cat "$work/check.log" >&2; exit 1; }
cat "$work/check.log"
grep -q '^meh leak report: 0 object(s) never freed' "$work/check.log" || exit 1
(
	cd "$work"
	MEHPROCS=8 MEH_LEAK=1 perl -e 'alarm 10; exec @ARGV' "$work/check"
) >"$work/parallel.log" 2>&1 || { cat "$work/parallel.log" >&2; exit 1; }
cat "$work/parallel.log"
grep -q '^meh leak report: 0 object(s) never freed' "$work/parallel.log" || exit 1
