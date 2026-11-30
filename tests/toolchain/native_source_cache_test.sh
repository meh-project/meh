#!/bin/sh
set -eu
compiler=${1:?fresh compiler required}
stdlib=${2:?standard library required}
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-native-source-cache.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$work"; else printf 'Native source cache artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$work/cache"
for target in darwin/arm64 linux/arm64 darwin/amd64 linux/amd64 windows/amd64; do
	dir="$work/${target%/*}-${target#*/}"
	mkdir -p "$dir/src"
	printf '@mod sample\nfn Preserved(n:int64) int64 { ret n * 3 + 2 }\n' > "$dir/src/keep.meh"
	cat > "$dir/src/branch.meh" <<'MEH'
@mod sample
fn Branch(n:int64) int64
{
	if n < 0 { ret Preserved(n) }
	if n == 7 { ret 41 }
	ret n - 5
}
fn Caller() int64 { ret Changed() }
MEH
	set -- --static
	out="$dir/libsample.a"
	if [ "$target" = windows/amd64 ]; then set --; out="$dir/sample.lib"; fi
	build() { "$compiler" build "$dir/src" -T "$target" --stdlib "$stdlib" --runtime none -o "$out" "$@" > "$dir/build.log" 2>&1 || { cat "$dir/build.log" >&2; exit 1; }; }
	for value in 1 2; do
		printf '@mod sample\nfn Changed() int64 { ret %d }\n' "$value" > "$dir/src/change.meh"
		build "$@" --record "$dir/$value.json"
		if [ "$value" = 1 ]; then cp "$out" "$dir/original"; fi
	done
	jq -e '[.events[] | select(.kind=="reuse-native-function" and (.from|endswith("/keep.meh")))] | length > 0' "$dir/2.json" >/dev/null
	jq -e '[.events[] | select(.kind=="reuse-native-function" and (.from|endswith("/change.meh")))] | length == 0' "$dir/2.json" >/dev/null
	jq -e '[.events[] | select(.kind=="reuse-parse" and (.from|endswith("/keep.meh")))] | length > 0' "$dir/2.json" >/dev/null
	jq -e '[.events[] | select(.kind=="reuse-machine-code" and (.from|endswith("/branch.meh")) and (.to|endswith("Branch")))] | length > 0' "$dir/2.json" >/dev/null
	if cmp -s "$out" "$dir/original"; then exit 1; fi
	cp "$out" "$dir/incremental"
	build "$@" --force
	cmp "$out" "$dir/incremental"
	printf 'Passed incremental and clean object comparison for %s\n' "$target"
done
