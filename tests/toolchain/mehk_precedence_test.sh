#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
stdlib=${2:-$root/stdlib}
# The build-path checks use the native internal Darwin linker.
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-precedence.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Precedence artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
export MEH_CACHE_DIR="$tmp/cache"
mkdir -p "$tmp/root/child" "$tmp/root/plain"
cat > "$tmp/root/mehkfile" <<'MEH'
@inc mehk
fn targets() { mehk.Child("child"); mehk.Child("plain") }
MEH
cat > "$tmp/root/child/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
 p = mehk.Project("example.test/precedence")
 b = p.Binary("probe")
 b.Source("main.meh")
 b.Optimisation("release", "debug")
 b.Runtime("auto")
 b.Linker("mld")
 mehk.AddProject(p)
}
MEH
cat > "$tmp/root/plain/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
 p = mehk.Project("example.test/plain")
 b = p.Binary("plain")
 b.Source("main.meh")
 mehk.AddProject(p)
}
MEH
for directory in child plain; do printf 'fn main() int64 { ret 0 }\n' > "$tmp/root/$directory/main.meh"; done
"$compiler" plan "$tmp/root/child" --stdlib "$stdlib" --json > "$tmp/native.json"
native_target=$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0])).fetch("projects")[0].fetch("targets")[0].fetch("configuration").fetch("target").fetch("value")' "$tmp/native.json")
sed "s/b.Runtime(\"auto\")/b.Triple(\"$native_target\"); b.Runtime(\"auto\")/" "$tmp/root/child/mehkfile" > "$tmp/native-plan"
mv "$tmp/native-plan" "$tmp/root/child/mehkfile"
run() { "$@" > "$tmp/command.log" 2>&1 || { printf 'Failed: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1; }; }
# Scalar settings: declarations win in the child; inherited CLI settings still
# reach the sibling. --override affects only explicitly supplied CLI settings.
for override in default override; do
 if [ "$override" = override ]; then set -- --override; else set --; fi
 run "$compiler" plan "$tmp/root" --stdlib "$stdlib" --json --opt=speed --runtime=full --linker=/missing-cli-linker --target=riscv64-unknown-linux-gnu "$@"
 ruby -rjson -e '
  p = JSON.parse(File.read(ARGV[0])); explicit = ARGV[1] == "override"
  local = p.fetch("children")[0].fetch("plan").fetch("projects")[0].fetch("targets")[0].fetch("configuration")
  inherited = p.fetch("children")[1].fetch("plan").fetch("projects")[0].fetch("targets")[0].fetch("configuration")
  {"target" => [ARGV[2], "riscv64-unknown-linux-gnu"], "optimisation" => ["debug", "speed"], "runtime" => ["auto", "full"], "linker" => ["mld", "/missing-cli-linker"]}.each do |key, values|
   abort unless local.fetch(key) == {"value" => values[explicit ? 1 : 0], "origin" => explicit ? "command-line" : "declared"}
   abort unless inherited.fetch(key) == {"value" => values[1], "origin" => "command-line"}
  end
 ' "$tmp/command.log" "$override" "$native_target"
done
run "$compiler" plan "$tmp/root/child" --stdlib "$stdlib" --json --override
ruby -rjson -e 'c = JSON.parse(File.read(ARGV[0])).fetch("projects")[0].fetch("targets")[0].fetch("configuration"); abort unless c.fetch("optimisation") == {"value" => "debug", "origin" => "declared"}' "$tmp/command.log"
# Validation happens after declarations replace the CLI linker, including on
# local run/install/package paths. No installation outside this fixture occurs.
run "$compiler" build "$tmp/root/child" --stdlib "$stdlib" --linker=/missing-cli-linker --runtime full --static-runtime --static-stdlib --target=riscv64-unknown-linux-gnu
run "$tmp/root/child/probe"
if "$compiler" build "$tmp/root/child" --stdlib "$stdlib" --linker=/missing-cli-linker --override --runtime none --static-runtime --static-stdlib > "$tmp/error" 2>&1; then exit 1; fi
rg -q 'missing-cli-linker' "$tmp/error"
run "$compiler" run "$tmp/root/child" --stdlib "$stdlib" --linker=/missing-cli-linker --static-runtime --static-stdlib
run "$compiler" install "$tmp/root/child" --prefix "$tmp/installed" --stdlib "$stdlib" --linker=/missing-cli-linker --static-runtime --static-stdlib
run "$tmp/installed/bin/probe"
run "$compiler" package "$tmp/root/child" --format zip --output "$tmp/probe.zip" --stdlib "$stdlib" --linker=/missing-cli-linker --static-runtime --static-stdlib
test -s "$tmp/probe.zip"
# A child may prefer external libraries over inherited --static. --override
# restores CLI priority, without making that child's declaration a default.
# Declare the runtime on the target itself.
sed 's/b.Runtime("auto")/b.Runtime("auto"); b.SharedRuntime("external")/' "$tmp/root/child/mehkfile" > "$tmp/changed"
mv "$tmp/changed" "$tmp/root/child/mehkfile"
for override in default override; do
 if [ "$override" = override ]; then set -- --override; else set --; fi
 run "$compiler" plan "$tmp/root" --stdlib "$stdlib" --json --static "$@"
 ruby -rjson -e '
  p = JSON.parse(File.read(ARGV[0])); explicit = ARGV[1] == "override"
  c = p.fetch("children")[0].fetch("plan").fetch("projects")[0].fetch("targets")[0].fetch("configuration")
  abort unless c.fetch("sharedRuntime") == {"value" => explicit ? "embedded" : "external", "origin" => explicit ? "command-line" : "declared"}
  abort unless c.fetch("static").fetch("value") == (explicit ? "true" : "false")
  sibling = p.fetch("children")[1].fetch("plan").fetch("projects")[0].fetch("targets")[0].fetch("configuration")
  abort unless sibling.fetch("static").fetch("value") == "true"
 ' "$tmp/command.log" "$override"
done
printf 'mehk declaration precedence and --override: ok\n'
