#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-source-modules.XXXXXX")
tmp=$(CDPATH= cd -- "$tmp" && pwd -P)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Module inventory artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
project="$tmp/source tree"
mkdir -p "$project/storage/deep" "$project/bridge" "$project/extra" "$project/unused"
# Inventory reads source units and never evaluates build definitions or hooks.
printf 'invalid mehkfile: must not run\n' > "$project/mehkfile"
cat > "$project/main.meh" <<'MEH'
@mod app
@inc ./storage
@inc ./bridge
fn main() { println(records.Code + bridge.Bridge() + sibling()) }
MEH
cat > "$project/sibling.meh" <<'MEH'
@mod app
@inc ./extra
fn sibling() int64 { ret extra.Value }
MEH
cat > "$project/storage/first.meh" <<'MEH'
@mod records
@inc ./deep
const Code:int64 = deep.Code
MEH
printf '@mod records\nconst Other:int64 = 2\n' > "$project/storage/second.meh"
printf '@mod deep\n@inc storage\nconst Code:int64 = 7\n' > "$project/storage/deep/deep.meh"
printf '@mod bridge\nfn Bridge() int64 { ret 3 }\n' > "$project/bridge/bridge.meh"
printf '@mod extra\nconst Value:int64 = 1\n' > "$project/extra/extra.meh"
printf 'invalid undeclared child\n' > "$project/unused/unused.meh"
run() { "$bound" -k 5 90 "$compiler" modules "$@" --stdlib "$root/stdlib"; }
run "$project" --json > "$tmp/directory.json"
run "$project/main.meh" --json > "$tmp/file.json"
cmp "$tmp/directory.json" "$tmp/file.json"
(cd "$project" && run --json) > "$tmp/default.json"
cmp "$tmp/directory.json" "$tmp/default.json"
"$compiler" modules --help > "$tmp/help"
grep -Fq -- '--json' "$tmp/help"
grep -Fq -- '--target' "$tmp/help"
run "$project" > "$tmp/text"
run "$project" > "$tmp/text-again"
cmp "$tmp/text" "$tmp/text-again"
ruby -rjson -e '
 p = JSON.parse(File.read(ARGV[0])); abort unless p["schema"] == "mehc-modules/v1"
 abort unless p["root"] == ARGV[2]
 entries = p.fetch("modules"); names = entries.map { |m| m.fetch("name") }
 abort unless names == names.sort && names.uniq == names
 %w[app records deep bridge extra runtime].each { |name| abort "missing #{name}" unless names.include?(name) }
 expected = {"app" => %w[main.meh sibling.meh], "records" => %w[storage/first.meh storage/second.meh], "deep" => ["storage/deep/deep.meh"]}
 expected.each { |name, files| abort "wrong files for #{name}" unless entries.find { |m| m["name"] == name }["files"] == files }
 entries.each { |m| abort unless m["files"] == m["files"].sort && m["files"].uniq == m["files"] }
 abort if entries.any? { |m| m["files"].any? { |f| f.include?("unused") } }
 text = entries.map { |m| m["name"] + "\n" + m["files"].map { |f| "  #{f}\n" }.join }.join
 abort unless File.read(ARGV[1]) == text
' "$tmp/directory.json" "$tmp/text" "$project"
# A different-module sibling is inspected by the loader but is not required.
printf '@mod unrelated\nconst Hidden:int64 = 1\n' > "$project/unrelated.meh"
run "$project/main.meh" --json > "$tmp/sibling.json"
cmp "$tmp/file.json" "$tmp/sibling.json"
rm "$project/unrelated.meh"
# Lexically simplifying link/../file can select a different source file.
mkdir -p "$tmp/lexical" "$tmp/physical/deep"
ln -s "$tmp/physical/deep" "$tmp/lexical/link"
printf '@mod wrong\nconst Value:int64 = 1\n' > "$tmp/lexical/pick.meh"
printf '@mod physical\nconst Value:int64 = 2\n' > "$tmp/physical/pick.meh"
run "$tmp/lexical/link/../pick.meh" --freestanding --json > "$tmp/linked.json"
ruby -rjson -e 'p=JSON.parse(File.read(ARGV[0])); abort unless p["modules"] == [{"name"=>"physical", "files"=>["pick.meh"]}]' "$tmp/linked.json"
# Platform overrides and implicit runtime selection follow the analyser.
mkdir "$tmp/portable"
printf '@mod portable\nfn Common() int64 { ret 1 }\n' > "$tmp/portable/value.meh"
printf '@mod portable\nfn Value() int64 { ret 2 }\n' > "$tmp/portable/value_linux.meh"
printf '@mod portable\nfn Value() int64 { ret 3 }\n' > "$tmp/portable/value_linux_arm64.meh"
run "$tmp/portable" --target aarch64-linux-gnu --freestanding --json > "$tmp/linux.json"
run "$tmp/portable" --target aarch64-apple-macos11 --freestanding --json > "$tmp/darwin.json"
ruby -rjson -e '
 a,b = ARGV.map { |p| JSON.parse(File.read(p)) }
 abort unless a["modules"] == [{"name" => "portable", "files" => ["value.meh", "value_linux_arm64.meh"]}]
 abort unless b["modules"] == [{"name" => "portable", "files" => ["value.meh"]}]
' "$tmp/linux.json" "$tmp/darwin.json"
# Local external-module aliases are resolved read-only, including transitives.
mkdir "$tmp/alias" "$tmp/dependency"
printf 'module example.com/local/alias\nmeh v1\nalias example.com/local/dep ../dependency\n' > "$tmp/alias/meh.mod"
printf 'module example.com/local/dep\nmeh v1\n' > "$tmp/dependency/meh.mod"
printf '@mod dependency\nconst Value:int64 = 4\n' > "$tmp/dependency/dep.meh"
printf '@inc example.com/local/dep\nfn main() { println(dependency.Value) }\n' > "$tmp/alias/main.meh"
run "$tmp/alias" --json > "$tmp/alias.json"
ruby -rjson -e 'p=JSON.parse(File.read(ARGV[0])); abort unless p["modules"].include?({"name"=>"dependency", "files"=>["../dependency/dep.meh"]})' "$tmp/alias.json"
test ! -e "$tmp/alias/meh.lock"
# Local and parameter receivers take precedence over the metadata namespace.
for format in text json; do
	if [ "$format" = json ]; then set -- --json; else set --; fi
	run "$root/tests/toolchain/fixtures/build_shadow/main.meh" "$@" > "$tmp/shadow-$format"
done
# Generated build values have string types even though inventory never runs
# their producers. Exercise both output formats with the ordinary build fixture.
mkdir "$tmp/build-values"
cp "$root/tests/toolchain/build_values.meh" "$tmp/build-values/main.meh"
run "$tmp/build-values/main.meh" > "$tmp/build-values.txt"
run "$tmp/build-values/main.meh" --json > "$tmp/build-values.json"
ruby -rjson -e '
 p = JSON.parse(File.read(ARGV[0])); abort unless p["schema"] == "mehc-modules/v1"
 abort unless p["modules"].include?({"name"=>"main", "files"=>["main.meh"]})
 abort unless File.read(ARGV[1]).include?("main\n  main.meh\n")
' "$tmp/build-values.json" "$tmp/build-values.txt"
mkdir "$tmp/build-values/dependency"
cat > "$tmp/build-values/sibling.meh" <<'MEH'
@mod app
@inc ./dependency
fn siblingValue() string { ret build.SIBLING() + dependency.Value() }
MEH
cat > "$tmp/build-values/dependency/value.meh" <<'MEH'
@mod dependency
fn Value() string { ret build.IMPORTED() }
MEH
# An executable build block would leave a marker if inventory evaluated it.
cat > "$tmp/build-values/main.meh" <<MEH
@mod app
@inc os
@build
{
	file, e = os.Create("$tmp/build-marker", 420)
	if e != nil { println(e.str()); exit(1) }
	file.close()
	println("GREETING=hello")
}
println(build.GREETING() + siblingValue())
MEH
run "$tmp/build-values/main.meh" > "$tmp/build-side-effect.txt"
test ! -e "$tmp/build-marker"
run "$tmp/build-values/main.meh" --json > "$tmp/build-side-effect.json"
test ! -e "$tmp/build-marker"
run "$tmp/build-values" --json > "$tmp/build-directory.json"
test ! -e "$tmp/build-marker"
cmp "$tmp/build-side-effect.json" "$tmp/build-directory.json"
ruby -rjson -e '
 p = JSON.parse(File.read(ARGV[0]))
 abort unless p["modules"].include?({"name"=>"app", "files"=>%w[main.meh sibling.meh]})
 abort unless p["modules"].include?({"name"=>"dependency", "files"=>["dependency/value.meh"]})
' "$tmp/build-side-effect.json"
reject() {
	pattern=$1; shift
	if run "$@" --json > "$tmp/out" 2> "$tmp/error"; then printf 'Invalid inventory accepted\n' >&2; exit 1; fi
	test ! -s "$tmp/out"
	grep -Fq "$pattern" "$tmp/error" || { cat "$tmp/error" >&2; exit 1; }
}
mkdir "$tmp/empty"
reject 'no .meh files' "$tmp/empty"
reject 'could not' "$tmp/missing.meh"
printf '@inc ./missing\nfn main() {}\n' > "$tmp/broken.meh"
reject "could not find relative module" "$tmp/broken.meh"
grep -Fq "$tmp/broken.meh" "$tmp/error"
printf 'fn main( {\n' > "$tmp/broken.meh"
reject 'error' "$tmp/broken.meh"
printf 'fn main() { absent() }\n' > "$tmp/broken.meh"
reject 'unknown' "$tmp/broken.meh"
printf 'println(build.MISSING("argument"))\n' > "$tmp/broken.meh"
reject 'build.MISSING() accepts no arguments' "$tmp/broken.meh"
printf '@mod dependency\nfn Value() string { ret build.IMPORTED(1) }\n' > "$tmp/build-values/dependency/value.meh"
reject 'build.IMPORTED() accepts no arguments' "$tmp/build-values/main.meh"
printf '@mod dependency\nfn Value() string { ret build.IMPORTED() }\n' > "$tmp/build-values/dependency/value.meh"
printf '@mod app\nfn siblingValue() int64 { ret build.SIBLING() }\n' > "$tmp/build-values/sibling.meh"
reject 'return' "$tmp/build-values/main.meh"
printf 'println(build.MISSING())\nabsent()\n' > "$tmp/broken.meh"
reject 'unknown' "$tmp/broken.meh"
printf 'fn main() { build = 1; build.MISSING() }\n' > "$tmp/broken.meh"
reject 'cannot call method on non-struct type int64' "$tmp/broken.meh"
reject 'target' "$project" --target invalid
printf 'module example.com/local/alias\nmeh v1\nreq example.com/local/dep v1\n' > "$tmp/alias/meh.mod"
cp "$tmp/alias/meh.mod" "$tmp/manifest-before"
reject 'not locked or cached' "$tmp/alias"
cmp "$tmp/manifest-before" "$tmp/alias/meh.mod"
test ! -e "$tmp/alias/meh.lock"
printf 'Source module inventory: resolved sources, imports, variants, aliases and diagnostics passed\n'
