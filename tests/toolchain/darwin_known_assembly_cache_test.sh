#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}
stdlib=${2:?standard library required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-known-assembly-cache.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Known assembly cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
mkdir "$tmp/source"
cp -R "$stdlib" "$tmp/stdlib"
printf '@inc os\nfn main() { println("assembly cache") }\n' > "$tmp/source/main.meh"
export MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" MEH_TRACE_PHASES=1
build() {
	"$compiler" build "$tmp/source" --stdlib "$tmp/stdlib" --static-runtime --static-stdlib --linker mld -o "$tmp/program" "$@" > "$tmp/$step.log" 2>&1 || { cat "$tmp/$step.log" >&2; exit 1; }
}
step=cold; build
"$tmp/program" > "$tmp/output"
printf 'assembly cache\n' > "$tmp/expected"
cmp "$tmp/output" "$tmp/expected"
stat -f '%N:%i:%m:%c:%z' "$tmp/program" > "$tmp/output-stat"
find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/record-stat"
[ -s "$tmp/record-stat" ]
step=warm; build
rg -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/warm.log"
rg -q 'libmeh_runtime.a: up to date \(cached\)' "$tmp/warm.log"
if rg -q ': compiling| arm64-reachability| arm64-validation| arm64-functions| arm64-link' "$tmp/warm.log"; then cat "$tmp/warm.log" >&2; exit 1; fi
stat -f '%N:%i:%m:%c:%z' "$tmp/program" > "$tmp/output-stat-after"
find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/record-stat-after"
cmp "$tmp/output-stat" "$tmp/output-stat-after"
cmp "$tmp/record-stat" "$tmp/record-stat-after"
printf '\n// source invalidation\n' >> "$tmp/source/main.meh"
step=source; build
rg -Fq -- "-> $tmp/program: compiling" "$tmp/source.log"
printf '\n// assembly invalidation\n' >> "$tmp/stdlib/os/asm/signal_darwin_arm64.s"
step=assembly; build
rg -Fq -- "-> $tmp/program: compiling" "$tmp/assembly.log"
step=option; build -O speed
rg -Fq -- "-> $tmp/program: compiling" "$tmp/option.log"
printf 'Known assembly/source/option invalidation, real hits and unchanged timestamps passed\n'
