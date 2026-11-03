#!/bin/sh
set -eu
compiler=${1:?usage: package_cli_cache_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-package-cli.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Package CLI artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/project" "$tmp/project/assets"
cat > "$tmp/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.test/package-cache")
	b = p.Binary("probe")
	b.Source("main.meh")
	p.Document("README.txt")
	p.Asset("assets")
	mehk.AddProject(p)
}
MEH
printf 'fn main() int64 { ret 17 }\n' > "$tmp/project/main.meh"
printf 'package documentation\n' > "$tmp/project/README.txt"
printf 'keep\n' > "$tmp/project/assets/keep"
printf 'remove\n' > "$tmp/project/assets/removed"
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache" CC=/__unused_package_cc__ CXX=/__unused_package_cxx__ MEH_BACKEND=
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT ZIPOPT TAR_OPTIONS GZIP
archive="$tmp/archive with spaces.zip"
package() { "$limit" -k 5 90 "$compiler" package "$tmp/project" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld --format zip --output "$archive"; }
package > "$tmp/first.log" 2>&1 || { cat "$tmp/first.log" >&2; exit 1; }
shasum -a 256 "$archive" > "$tmp/archive.sha256"
find "$tmp/cache" -name package-zip.entry -exec shasum -a 256 {} + > "$tmp/record.sha256"
test -s "$tmp/record.sha256"
package > "$tmp/warm.log" 2>&1 || { cat "$tmp/warm.log" >&2; exit 1; }
grep -Fq "$archive (cached)" "$tmp/warm.log"
shasum -a 256 -c "$tmp/archive.sha256" > "$tmp/archive.verify.log"
shasum -a 256 -c "$tmp/record.sha256" > "$tmp/record.verify.log"
rm "$tmp/project/assets/removed"
package > "$tmp/removed.log" 2>&1 || { cat "$tmp/removed.log" >&2; exit 1; }
if grep -Fq "$archive (cached)" "$tmp/removed.log"; then cat "$tmp/removed.log" >&2; exit 1; fi
/usr/bin/unzip -q "$archive" -d "$tmp/extracted"
base="$tmp/extracted/project"
cmp "$tmp/project/README.txt" "$base/share/package-cache/docs/README.txt"
cmp "$tmp/project/assets/keep" "$base/share/package-cache/assets/keep"
test ! -e "$base/share/package-cache/assets/removed"
status=0
"$base/bin/probe" || status=$?
test "$status" = 17
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok package CLI reuses its frozen generation and excludes removed ZIP members\n'
