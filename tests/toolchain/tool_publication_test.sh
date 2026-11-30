#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: tool_publication_test.sh COMPILER STDLIB}
stdlib=${2:?standard library required}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
case "$stdlib" in /*) ;; *) stdlib=$PWD/$stdlib ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-tool-publication.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Plugin publication artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR=$work/cache MEH_PLUGIN_DIR=$work/plugins
id=toolchain.freebsd-arm64
dir=$MEH_PLUGIN_DIR/$id@15.1
cd "$work"
mkdir -p "$MEH_PLUGIN_DIR"
# Exercise the publisher without an external download. The stub cleanup only
# handles the one manifest that this fixture places in a candidate payload.
cat >publisher.meh <<'MEH'
@inc os
fn removeTree(path:string) string
{
	_ = os.Remove(os.PathJoin(path, "manifest.json"))
	e = os.RemoveDir(path)
	if e != nil { ret e.str() }
	ret ""
}

fn main() int64
{
	e = publishToolPayload(argv[0], argv[1], argv[2], true)
	if e != nil { eprintln(e.str()); ret 1 }
	ret 0
}
MEH
sed -n '/^fn publishToolPayload(/,/^}/p' "$root/mehc/tooling/toolchain/tool_install.meh" >>publisher.meh
sed -n '/^fn atomicModuleFile(/,/^}/p' "$root/mehc/build/modules/module_resolver.meh" >>publisher.meh
"$compiler" build publisher.meh --stdlib "$stdlib" --static-runtime --static-stdlib -o publisher
payload() {
	mkdir "$1"
	printf '{"version":"15.1","fixture":"%s"}\n' "$1" >"$1/manifest.json"
}
selected() { "$compiler" tool status --path "$id"; }
payload original
./publisher original "$dir" 100-1
test "$(selected)" = "$dir"
printf obstructed >"$dir/.meh-generations"
payload failed
if ./publisher failed "$dir" 100-2; then exit 1; fi
test "$(selected)" = "$dir"
test -f failed/manifest.json
rm "$dir/.meh-generations"
payload next
./publisher next "$dir" 100-3 &
writer=$!
case "$(selected)" in "$dir"|"$dir/.meh-generations/100-3") ;; *) exit 1 ;; esac
wait "$writer"
test "$(selected)" = "$dir/.meh-generations/100-3"
grep -Fq '"fixture":"original"' "$dir/manifest.json"
grep -Fq '"fixture":"next"' "$(selected)/manifest.json"
"$compiler" tool remove "$id"
test ! -e "$dir"
"$compiler" cache plugins clear
printf 'Plugin publication, recovery and lookup checks passed\n'
