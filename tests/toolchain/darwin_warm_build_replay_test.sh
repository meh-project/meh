#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}
stdlib=${2:?standard library required}
export TMPDIR=/tmp/meh-build
work=$(mktemp -d "$TMPDIR/meh-warm-replay.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Warm replay artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -R "$stdlib" "$work/stdlib"
stdlib=$work/stdlib

project=$work/project
prefix=$work/install
mkdir -p "$project/src" "$project/value"
cat > "$project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("test/warm-replay")
	b = p.Binary("app")
	b.Source("src")
	mehk.AddProject(p)
}
MEH
cat > "$project/src/main.meh" <<'MEH'
@inc os
@inc value
fn main() int64 { ret value.Value() }
MEH
write_value() { printf '@mod value\nfn Value() int64 { ret %s }\n' "$2" > "$1"; }
write_value "$project/value/main.meh" 17
export MEH_CACHE_DIR="$work/cache" MEH_TRACE_PHASES=1
unset MEH_LEAK MEH_BACKEND MEH_BACKEND_OBJECT_ONLY

run() {
	step=$1; shift
	"$compiler" "$@" "$project" --stdlib "$stdlib" --macos-version 15.0 > "$work/$step.log" 2>&1
}
hit() {
	grep -q 'cache-analysis-reused' "$work/$1.log"
	! grep -F "$project/src/" "$work/$1.log" | grep -Eq ' directory-parse$| analyse$| arm64-link$'
}
miss() {
	grep -F "$project/src/" "$work/$1.log" | grep -q ' analyse$'
	! grep -q 'cache-analysis-reused' "$work/$1.log"
}
returns() {
	status=0
	"$prefix/bin/app" || status=$?
	[ "$status" = "$1" ]
}

run cold install --prefix "$prefix"
miss cold
returns 17
inode=$(stat -f '%i' "$prefix/bin/app")
run warm install --prefix "$prefix"
hit warm
[ "$(stat -f '%i' "$prefix/bin/app")" = "$inode" ]
run warm_build build
hit warm_build

printf '\n' >> "$stdlib/os/asm/signal_darwin_arm64.s"
run changed_assembly build
miss changed_assembly
run warm_assembly build
hit warm_assembly

rm "$project/app"
run restore build
hit restore
cmp "$project/app" "$prefix/bin/app"

write_value "$project/value/main.meh" 23
run changed_transitive install --prefix "$prefix"
miss changed_transitive
returns 23
write_value "$project/value.meh" 29
run higher_priority install --prefix "$prefix"
miss higher_priority
returns 29

replay=$(find "$MEH_CACHE_DIR/build" -name app.replay)
printf 'truncated' > "$replay"
run damaged_replay build
miss damaged_replay
run repaired_replay build
hit repaired_replay

run forced build --force
miss forced
printf 'changed installed bytes\n' >> "$prefix/bin/app"
chmod 700 "$prefix/bin/app"
run repair install --prefix "$prefix"
hit repair
returns 29
cmp "$project/app" "$prefix/bin/app"
[ "$(stat -f '%Lp' "$prefix/bin/app")" = 755 ]

run changed_option build --strip never
miss changed_option
run warm_option build --strip never
hit warm_option

run static_cold build --static
archive=$(find "$MEH_CACHE_DIR/runtime-static" -name libmeh_runtime.a)
header=$(dirname "$archive")/meh_runtime.h
test -s "$header"
cp "$header" "$work/expected.h"
rm "$project/app" "$archive" "$header"
run static_restore build --static
hit static_restore
grep -F "$archive cache-analysis-reused" "$work/static_restore.log" >/dev/null
grep -F "$project/app cache-analysis-reused" "$work/static_restore.log" >/dev/null
cmp "$header" "$work/expected.h"
test -s "$archive"
if otool -L "$project/app" | grep -q 'libmeh_'; then exit 1; fi
status=0; "$project/app" || status=$?
test "$status" = 29

# A damaged archive record must rebuild from sources even when its consumer
# has a valid entry. Verify the resulting archive and executable together.
archive_record=$(find "$MEH_CACHE_DIR/build" -name libmeh_runtime.entry -path '*/runtime-static/*')
printf 'truncated' > "$archive_record"
rm "$archive" "$header"
run static_repair build --static
grep 'meh_runtime_static.meh analyse$' "$work/static_repair.log" >/dev/null
cmp "$header" "$work/expected.h"
test -s "$archive"
cp "$archive" "$work/previous.a"
printf '\n.text\nret\n' >> "$stdlib/runtime/asm/byte_move_darwin_arm64.s"
run changed_runtime build --static
grep 'meh_runtime_static.meh analyse$' "$work/changed_runtime.log" >/dev/null
grep -F "$project/src/" "$work/changed_runtime.log" | grep ' analyse$' >/dev/null
if cmp -s "$archive" "$work/previous.a"; then exit 1; fi
status=0; "$project/app" || status=$?
test "$status" = 29
printf 'Warm replay: skipped target analysis and link, restored missing outputs, invalidated source discovery and repaired installation\n'
