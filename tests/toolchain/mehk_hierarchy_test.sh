#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d /tmp/meh-hierarchy-test.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Hierarchy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
export MEH_CACHE_DIR="$tmp/cache" MEH_HIERARCHY_LOG="$tmp/order"
run() { "$@" > "$tmp/command.log" 2>&1 || { cat "$tmp/command.log" >&2; exit 1; }; }
fail() { printf '%s\n' "$*" >&2; exit 1; }
project="$tmp/project"
mkdir -p "$project/tools/deep" "$project/second" "$project/ignored" "$project/no-plan"
# Every hook appends its identity to a shared order log. Local declarations
# differ deliberately, so inheritance and shared interpreter contexts fail.
write_plan() {
 directory=$1 name=$2 optimisation=$3
 cat > "$directory/mehkfile" <<MEH
@inc mehk
@inc os
fn targets()
{
 p = mehk.Project("example.test/$name")
 p.OutputDir("images-$name")
 p.Directory("stage")
 b = p.Binary("$name")
 b.Source("main.meh")
 b.Optimisation("release", "$optimisation")
 mehk.AddProject(p)
}
fn after()
{
 path, _ = os.Getenv("MEH_HIERARCHY_LOG")
 previous, _ = os.Readfile(path)
 _ = os.Writefile(path, previous + "$name ")
}
fn cleanup()
{
 path, _ = os.Getenv("MEH_HIERARCHY_LOG")
 previous, _ = os.Readfile(path)
 _ = os.Writefile(path, previous + "clean-$name ")
}
MEH
 printf 'fn main() int64 { ret 0 }\n' > "$directory/main.meh"
}
write_plan "$project/tools" tools debug
write_plan "$project/tools/deep" deep balanced
write_plan "$project/second" second balanced
sed 's/b.Source("main.meh")/b.Source("main.meh"); b.Static()/' "$project/tools/mehkfile" > "$tmp/static-tools"
mv "$tmp/static-tools" "$project/tools/mehkfile"
cat >> "$project/tools/mehkfile" <<'MEH'
fn configure() { mehk.Child("deep") }
MEH
cat > "$project/mehkfile" <<'MEH'
@inc mehk
@inc os
fn targets() { mehk.Child("tools"); mehk.Child("second") }
fn after()
{
 path, _ = os.Getenv("MEH_HIERARCHY_LOG")
 previous, _ = os.Readfile(path)
 _ = os.Writefile(path, previous + "root ")
}
fn cleanup()
{
 path, _ = os.Getenv("MEH_HIERARCHY_LOG")
 previous, _ = os.Readfile(path)
 _ = os.Writefile(path, previous + "clean-root ")
}
MEH
printf 'this undeclared mehkfile must never be evaluated\n' > "$project/ignored/mehkfile"
plan() { "$compiler" plan "$project" --stdlib "$stdlib" --json "$@"; }
run plan
cp "$tmp/command.log" "$tmp/plan.json"
ruby -rjson -e '
 p = JSON.parse(File.read(ARGV[0])); abort unless p.fetch("buildOrder") == "children-first" && p.fetch("projects").empty?
 children = p.fetch("children"); abort unless children.map { |c| c.fetch("directory") } == %w[tools second]
 t = children[0].fetch("plan"); abort unless t.fetch("children")[0].fetch("directory") == "deep"
 abort unless t.fetch("projects")[0].fetch("outputDirectory") == "images-tools"
 abort unless t.fetch("projects")[0].fetch("targets")[0].fetch("configuration").fetch("optimisation").fetch("value") == "debug"
 own = t.fetch("projects")[0].fetch("targets")[0].fetch("configuration").fetch("static")
 abort unless own == {"value" => "true", "origin" => "declared"}
 [t.fetch("children")[0].fetch("plan"), children[1].fetch("plan")].each do |child|
  abort unless child.fetch("projects")[0].fetch("targets")[0].fetch("configuration").fetch("static").fetch("value") == "false"
 end
' "$tmp/plan.json"
test ! -e "$tmp/order"
run "$compiler" plan "$project" --stdlib "$stdlib"
rg -q 'Build order: children-first' "$tmp/command.log"
rg -q 'Child: deep' "$tmp/command.log"
run plan --opt=balanced --override
ruby -rjson -e 'p = JSON.parse(File.read(ARGV[0])); t = p.fetch("children")[0].fetch("plan").fetch("projects")[0].fetch("targets")[0]; abort unless t.fetch("configuration").fetch("optimisation").fetch("value") == "balanced"' "$tmp/command.log"
# Original CLI flags reach every node, including grandchildren.
run plan --static --override
ruby -rjson -e '
 def check(p)
  p.fetch("projects").each do |project|
   project.fetch("targets").each do |target|
    abort unless target.fetch("configuration").fetch("static") == {"value" => "true", "origin" => "command-line"}
   end
  end
  p.fetch("children", []).each { |child| check(child.fetch("plan")) }
 end
 check(JSON.parse(File.read(ARGV[0])))
' "$tmp/command.log"
build() { build_dir=$1; shift; "$compiler" build "$build_dir" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib "$@"; }
run build "$project" --static
test "$(cat "$tmp/order")" = 'deep tools second root '
for child in tools/tools tools/deep/deep second/second; do test -x "$project/$child"; done
: > "$tmp/order"
run build "$project/tools"
test "$(cat "$tmp/order")" = 'deep tools '
# ParentFirst is local to the declaring node.
printf '\nfn configure() { mehk.ParentFirst() }\n' >> "$project/mehkfile"
sed 's/fn configure() { mehk.Child("deep") }/fn configure() { mehk.Child("deep"); mehk.ParentFirst() }/' "$project/tools/mehkfile" > "$tmp/changed"
mv "$tmp/changed" "$project/tools/mehkfile"
: > "$tmp/order"
run build "$project"
test "$(cat "$tmp/order")" = 'root tools deep second '
# Hierarchies never broadcast an output override.
if "$compiler" build "$project" --stdlib "$stdlib" -o "$tmp/override" > "$tmp/error" 2>&1; then fail 'hierarchical output accepted'; fi
rg -q -- '--output.*hierarchical' "$tmp/error"
# Clean runs parent first, once each, and leaves undeclared and foreign files.
for directory in "$project/tools" "$project/tools/deep" "$project/second"; do mkdir "$directory/stage"; printf keep > "$directory/foreign"; done
: > "$tmp/order"
run "$compiler" clean "$project"
test "$(cat "$tmp/order")" = 'clean-root clean-tools clean-deep clean-second '
for child in tools/tools tools/deep/deep second/second; do test ! -e "$project/$child"; done
for directory in "$project/tools" "$project/tools/deep" "$project/second"; do test ! -e "$directory/stage"; test -f "$directory/foreign"; done
test -f "$project/ignored/mehkfile"
cp "$project/mehkfile" "$tmp/root-plan"
# Resolve the whole hierarchy before building any earlier valid child.
for bad in . .. missing no-plan /tmp; do
 cp "$tmp/root-plan" "$project/mehkfile"
 printf '\nfn targetsDarwin() { mehk.Child("%s") }\nfn targetsLinux() { mehk.Child("%s") }\n' "$bad" "$bad" >> "$project/mehkfile"
 : > "$tmp/order"
 if build "$project" > "$tmp/error" 2>&1; then fail "invalid child accepted: $bad"; fi
 rg -q 'mehkfile: child' "$tmp/error"
 test ! -s "$tmp/order"
 test ! -e "$project/tools/tools"
done
ln -s tools "$project/alias"
cp "$tmp/root-plan" "$project/mehkfile"
printf '\nfn targetsDarwin() { mehk.Child("alias") }\nfn targetsLinux() { mehk.Child("alias") }\n' >> "$project/mehkfile"
if plan > "$tmp/error" 2>&1; then fail 'duplicate symlink alias accepted'; fi
rg -q 'duplicate child directory' "$tmp/error"
ln -s "$tmp" "$project/escape"
sed 's/Child("alias")/Child("escape")/' "$project/mehkfile" > "$tmp/changed"
mv "$tmp/changed" "$project/mehkfile"
if plan > "$tmp/error" 2>&1; then fail 'escaping symlink accepted'; fi
rg -q 'proper descendant' "$tmp/error"
cp "$tmp/root-plan" "$project/mehkfile"
# Failing local compilation stops later children and the parent hook.
printf 'fn main() { missing() }\n' > "$project/tools/deep/main.meh"
: > "$tmp/order"
if build "$project" > "$tmp/error" 2>&1; then fail 'child failure ignored'; fi
rg -q 'build failed in plan.*tools/deep/mehkfile' "$tmp/error"
test "$(cat "$tmp/order")" = 'root tools '
# Frozen declarations are rejected in both lifecycle passes.
for hook in after cleanup; do
 for declaration in 'mehk.Child("deep")' 'mehk.ParentFirst()'; do
  mkdir -p "$tmp/frozen/child"
  : > "$tmp/frozen/child/mehkfile"
  printf '@inc mehk\nfn targets() { mehk.Child("child") }\nfn %s() { %s }\n' "$hook" "$declaration" > "$tmp/frozen/mehkfile"
  if [ "$hook" = after ]; then
   if build "$tmp/frozen" > "$tmp/error" 2>&1; then fail 'late declaration accepted'; fi
  else
   if "$compiler" clean "$tmp/frozen" > "$tmp/error" 2>&1; then fail 'late declaration accepted'; fi
  fi
  rg -q 'plan is frozen' "$tmp/error"
 done
done
printf 'mehk hierarchy: ok\n'
# Parent-first hooks may change files on disk; a child's graph and hook must
# still come from the source context captured before any target is compiled.
held="$tmp/held"
mkdir -p "$held/child"
write_plan "$held/child" held balanced
cp "$held/child/mehkfile" "$tmp/held-original"
cat > "$held/mehkfile" <<'MEH'
@inc mehk
@inc os
fn targets() { mehk.Child("child"); mehk.ParentFirst() }
fn after()
{
 root, _ = os.Getenv("MEHK_DIR")
 _ = os.Writefile(root + "/child/mehkfile", "invalid replacement")
}
MEH
: > "$tmp/order"
run build "$held"
test "$(cat "$tmp/order")" = 'held '
entry=$(find "$tmp/cache" -name held.entry -type f)
test -n "$entry"
head -n 2 "$entry" | tail -n 1 > "$tmp/old-identity"
sed 's/previous + "held "/previous + "changed "/' "$tmp/held-original" > "$held/child/mehkfile"
: > "$tmp/order"
run build "$held"
test "$(cat "$tmp/order")" = 'changed '
head -n 2 "$entry" | tail -n 1 > "$tmp/new-identity"
if cmp -s "$tmp/old-identity" "$tmp/new-identity"; then fail 'changed child plan reused old identity'; fi
# Flat plan output remains byte-for-byte compatible with the previous compiler.
cp "$tmp/held-original" "$held/child/mehkfile"
run "$compiler" plan "$held/child" --stdlib "$stdlib" --json
ruby -rjson -e 'p = JSON.parse(File.read(ARGV[0])); abort if p.key?("children") || p.key?("buildOrder")' "$tmp/command.log"
printf 'mehk hierarchy captured contexts: ok\n'
# Run builds only local targets and does not resolve a declared child.
cp "$tmp/held-original" "$held/child/mehkfile"
printf '\nfn configure() { mehk.Child("missing") }\n' >> "$held/child/mehkfile"
: > "$tmp/order"
run "$compiler" run "$held/child" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib
test "$(cat "$tmp/order")" = 'held '
# Empty flat plans keep their historical no-build/no-after behaviour.
printf '@inc os\nfn after() { path, _ = os.Getenv("MEH_HIERARCHY_LOG"); _ = os.Writefile(path, "unexpected") }\n' > "$tmp/frozen/mehkfile"
: > "$tmp/order"
run build "$tmp/frozen"
test ! -s "$tmp/order"
printf 'mehk hierarchy local-command compatibility: ok\n'
