#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: multi_target_archive_cache_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-multi-target-cache.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"
	else printf 'Multi-target archive cache artefacts: %s\n' "$work" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
archive_tool=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
limit=$(command -v gtimeout || command -v timeout)
mkdir "$work/project"
export MEH_CACHE_DIR="$work/cache" MEH_BACKEND=
cat > "$work/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("local/multi-target-cache")
	l = p.StaticLibrary("sample")
	l.Source("sample.meh")
	mehk.AddProject(p)
}
MEH
printf 'fn Add(a:int64, b:int64) int64 { ret a + b }\n' > "$work/project/sample.meh"
targets=darwin/arm64,darwin/x86_64,linux/arm64,linux/x86_64
build()
{
	log="$work/$1.log"
	if ! "$limit" -k 5 150 "$compiler" build "$work/project" --stdlib "$stdlib" \
		--target "$targets" --runtime none --static-runtime --static-stdlib \
		--strip never --sysroot / --workers 1 > "$log" 2>&1 || grep -q '^error:' "$log"; then
		cat "$log" >&2
		exit 1
	fi
}

archive_bytes()
{
	archive="$work/project/libsample-$1.a"
	member=$("$archive_tool" t "$archive" | sed -n '1p')
	[ -n "$member" ]
	"$archive_tool" p "$archive" "$member" | od -An -tx1 -j "$2" -N "$3" | tr -d ' \n'
}

build cold
[ "$(archive_bytes darwin-arm64 0 8)" = cffaedfe0c000001 ]
[ "$(archive_bytes darwin-x86_64 0 8)" = cffaedfe07000001 ]
[ "$(archive_bytes linux-arm64 0 4)" = 7f454c46 ]
[ "$(archive_bytes linux-arm64 18 2)" = b700 ]
[ "$(archive_bytes linux-x86_64 0 4)" = 7f454c46 ]
[ "$(archive_bytes linux-x86_64 18 2)" = 3e00 ]

build warm
for target in darwin-arm64 darwin-x86_64 linux-arm64 linux-x86_64; do
	grep -Fq "libsample-$target.a: up to date (cached)" "$work/warm.log"
done

record=$(find "$MEH_CACHE_DIR" -name 'libsample-linux-arm64.entry' -type f -print)
[ -f "$record" ]
rm "$record"
build single-miss
for target in darwin-arm64 darwin-x86_64 linux-x86_64; do
	grep -Fq "libsample-$target.a: up to date (cached)" "$work/single-miss.log"
done
grep -Fq 'libsample-linux-arm64.a: linked' "$work/single-miss.log"
[ -f "$record" ]
[ "$(archive_bytes linux-arm64 18 2)" = b700 ]
printf 'Four independent cross-target archive caches passed, including an isolated miss\n'
