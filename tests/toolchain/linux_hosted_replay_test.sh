#!/bin/sh
set -eu
compiler=$(realpath "${1:?usage: linux_hosted_replay_test.sh COMPILER STDLIB}")
stdlib=$(realpath "${2:?standard library required}")
case "$(uname -s):$(uname -m)" in Linux:aarch64|Linux:arm64|Linux:x86_64) ;; *) exit 0 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-linux-replay.XXXXXX")
cleanup()
{
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$work"
	else printf 'Linux replay artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$work/cache" MEH_TRACE_PHASES=1 MEH_EXTERNAL_TOOLS=deny
unset MEH_BACKEND_OBJECT_ONLY
cd "$work"
mkdir app value
cat > mehkfile <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/linux-replay")
	b = p.Binary("probe")
	b.Source("app")
	mehk.AddProject(p)
}
MEH
cat > app/main.meh <<'MEH'
@inc value
fn main() { println(value.Value()) }
MEH
write_value() { printf '@mod value\nfn Value() int64 { ret %s }\n' "$1" > value/main.meh; }
build()
{
	"$compiler" build --stdlib "$stdlib" > "$1.log" 2>&1 || { cat "$1.log" >&2; return 1; }
}
expect_replay()
{
	grep -Fq 'cache-analysis-reused' "$1.log" || { cat "$1.log" >&2; return 1; }
}
expect_analysis()
{
	if grep -Fq 'cache-analysis-reused' "$1.log"; then cat "$1.log" >&2; return 1; fi
}

write_value 42
build cold
expect_analysis cold
test "$(./probe)" = 42
build warm
expect_replay warm
rm probe
build restore
expect_replay restore
test "$(./probe)" = 42
write_value 43
build changed
expect_analysis changed
test "$(./probe)" = 43
printf '%s\n' 'Linux hosted replay skipped analysis and invalidated changed sources'
