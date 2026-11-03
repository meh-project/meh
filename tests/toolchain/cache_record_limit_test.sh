#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-cache-record-limit.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Cache limit artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
ruby - "$tmp/source/main.meh" <<'RUBY'
File.open(ARGV[0], 'w') do |file|
	file.write('fn main() int64 { value = "')
	file.write('A' * 2097152)
	file.write('"; ret int64(value[len(argv) % len(value)]) - 65 }' + "\n")
end
RUBY
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND=
unset MEH_LEAK MEH_BACKEND_OBJECT_ONLY
build() { "$limit" -k 5 90 "$compiler" build "$tmp/source/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld --strip never -o "$tmp/program" "$@"; }
build > "$tmp/default.log" 2>&1 || { cat "$tmp/default.log" >&2; exit 1; }
"$tmp/program"
[ "$(wc -c < "$tmp/program")" -gt 1048576 ]
find "$tmp/cache" -name '*.entry' -type f -exec shasum -a 256 {} + > "$tmp/entries.sha256"
[ -s "$tmp/entries.sha256" ]
find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N %i %m %c %z' {} + | sort > "$tmp/entries.stat"
shasum -a 256 "$tmp/program" > "$tmp/program.sha256"
build --cache-record-limit 1 > "$tmp/small.log" 2>&1 || { cat "$tmp/small.log" >&2; exit 1; }
grep -Fq 'build cache record exceeds --cache-record-limit' "$tmp/small.log"
if grep -Fq 'up to date (cached)' "$tmp/small.log"; then cat "$tmp/small.log" >&2; exit 1; fi
"$tmp/program"
for policy in 16 1024; do
	build --cache-record-limit "$policy" > "$tmp/$policy.log" 2>&1 || { cat "$tmp/$policy.log" >&2; exit 1; }
	grep -Fq 'up to date (cached)' "$tmp/$policy.log"
done
shasum -a 256 -c "$tmp/program.sha256" > "$tmp/program.verify.log"
shasum -a 256 -c "$tmp/entries.sha256" > "$tmp/entries.verify.log"
find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N %i %m %c %z' {} + | sort > "$tmp/entries-after.stat"
cmp "$tmp/entries.stat" "$tmp/entries-after.stat"
for invalid in 0 -1 1025 9223372036854775807 abc 1.5; do
	if build --cache-record-limit="$invalid" > "$tmp/invalid-$invalid.log" 2>&1; then printf 'invalid cache limit accepted: %s\n' "$invalid" >&2; exit 1; fi
	grep -Fq 'cache-record-limit' "$tmp/invalid-$invalid.log"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok cache limit CLI: default, lower/raised/maximum limits, unchanged entries and invalid options\n'
