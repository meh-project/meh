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
mkdir -p "$tmp/mehc/asm"
touch "$tmp/mehkfile" "$tmp/mehc/mehkfile"
printf '@mod mehc\n@asm darwin/arm64 "asm/execution_darwin_arm64.s"\nextern fn ImportedValue() int64\n' > "$tmp/mehc/build_execution_darwin_arm64.meh"
printf '.text\n.globl _ImportedValue\n_ImportedValue: mov x0, #17\n ret\n' > "$tmp/mehc/asm/execution_darwin_arm64.s"
printf '@inc mehc\nfn main() { println("{}", mehc.ImportedValue()) }\n' > "$tmp/source/main.meh"
step=import; build
test "$("$tmp/program")" = 17
step=import-warm; build
rg -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/import-warm.log"
printf '\n// Rebuild the importer.\n' >> "$tmp/source/main.meh"
step=import-source; build --record "$tmp/relink.json"
jq -e '.. | objects | select(.kind == "reuse-object" and (.from | endswith("asm/execution_darwin_arm64.s")))' "$tmp/relink.json" >/dev/null
sed 's/#17/#19/' "$tmp/mehc/asm/execution_darwin_arm64.s" > "$tmp/changed.s"
mv "$tmp/changed.s" "$tmp/mehc/asm/execution_darwin_arm64.s"
step=import-edited; build
rg -Fq -- "-> $tmp/program: compiling" "$tmp/import-edited.log"
test "$("$tmp/program")" = 19
printf '.include "body.inc"\n' > "$tmp/mehc/asm/execution_darwin_arm64.s"
printf '.text\n.globl _ImportedValue\n_ImportedValue: mov x0, #23\n ret\n' > "$tmp/mehc/asm/body.inc"
step=include; build
test "$("$tmp/program")" = 23
printf '\n// Relink with the same included assembly.\n' >> "$tmp/source/main.meh"
step=include-warm; build --record "$tmp/include.json"
jq -e '.events[] | select(.kind == "reuse-object" and (.from | endswith("asm/execution_darwin_arm64.s")))' "$tmp/include.json" >/dev/null
sed 's/#23/#29/' "$tmp/mehc/asm/body.inc" > "$tmp/changed.s"
mv "$tmp/changed.s" "$tmp/mehc/asm/body.inc"
step=include-edited; build --record "$tmp/edited.json"
jq -e '[.events[] | select(.kind == "reuse-object" and (.from | endswith("asm/execution_darwin_arm64.s")))] | length == 0' "$tmp/edited.json" >/dev/null
test "$("$tmp/program")" = 29
cat > "$tmp/mehc/asm/execution_darwin_arm64.s" <<'ASM'
.macro read_header directive
.\directive "body.inc"
.endm
read_header include
ASM
step=macro-include; build
sed 's/#29/#31/' "$tmp/mehc/asm/body.inc" > "$tmp/changed.s"
mv "$tmp/changed.s" "$tmp/mehc/asm/body.inc"
step=macro-include-edited; build
test "$("$tmp/program")" = 31
printf '@mod main\n@asm darwin/arm64 "value.s"\nextern fn ProjectValue() int64\nfn main() { println(ProjectValue()) }\n' > "$tmp/source/main.meh"
printf '.text\n.globl _ProjectValue\n_ProjectValue: mov x0, #37\n ret\n' > "$tmp/source/value.s"
step=project-asm; build
test "$("$tmp/program")" = 37
stat -f '%i:%m:%c' "$tmp/program" > "$tmp/project-before"
step=project-asm-warm; build
rg -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/$step.log"
stat -f '%i:%m:%c' "$tmp/program" | cmp "$tmp/project-before" -
sed 's/#37/#41/' "$tmp/source/value.s" > "$tmp/changed.s"
mv "$tmp/changed.s" "$tmp/source/value.s"
step=project-asm-edited; build
test "$("$tmp/program")" = 41
printf 'Known assembly/source/option invalidation, real hits and unchanged timestamps passed\n'
