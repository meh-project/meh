#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler path required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
limit=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-mld-runtime.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'mld runtime artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/main.meh" <<'MEH'
@inc runtime
struct State { expected:int64 }
mut Seed:State = new State{expected:69632}
fn Worker(done:chan[int64], value:int64)
{
	total:int64 = 0
	for i = 0; i < 128; i += 1 { total += value + i }
	done <- total
}
fn main() int64
{
	if runtime.WorkerCount() != 8 { ret 1 }
	done = new(chan[int64], 8)
	a = co Worker(done, 1); b = co Worker(done, 2)
	c = co Worker(done, 3); d = co Worker(done, 4)
	e = co Worker(done, 5); f = co Worker(done, 6)
	g = co Worker(done, 7); h = co Worker(done, 8)
	total:int64 = 0
	for i = 0; i < 8; i += 1 { total += <-done }
	wait(a); wait(b); wait(c); wait(d); wait(e); wait(f); wait(g); wait(h)
	close(done); free(done)
	if total != Seed.expected { ret 2 }
	Seed = new State
	println("mld runtime workers: 8, result: {}", total)
	ret 0
}
MEH
printf 'mld runtime workers: 8, result: 69632\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for linker in /usr/bin/ld mld; do
	name=apple; if [ "$linker" = mld ]; then name=meh; fi
	MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 180 "$compiler" build "$tmp/main.meh" --stdlib "$root/stdlib" \
		--runtime full --static-runtime --static-stdlib --strip always --linker "$linker" --force -o "$tmp/$name" > "$tmp/$name.build.log" 2>&1 || { cat "$tmp/$name.build.log" >&2; exit 1; }
	/usr/bin/codesign --verify --strict "$tmp/$name"
	xcrun dyld_info -validate_only "$tmp/$name" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
	MEHPROCS=8 MEH_LEAK=1 "$limit" -k 5 30 "$tmp/$name" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
	diff -u "$tmp/expected.stdout" "$tmp/stdout"
	diff -u "$tmp/expected.stderr" "$tmp/stderr"
	printf 'mld full static runtime: %s passed\n' "$name"
done
