#!/bin/sh
set -eu
compiler=${1:?usage: darwin_provider_alias_cache_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-provider-alias-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Provider alias cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source" "$tmp/providers"
cat > "$tmp/providers/real.tbd" <<'TBD'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libAliasControl.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ _fixtureValue ]
...
TBD
ln -s real.tbd "$tmp/providers/alias.tbd"
printf 'extern fn fixtureValue() int64\nfn main() int64 { ret fixtureValue() }\n' > "$tmp/source/main.meh"
cat > "$tmp/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
 p = mehk.Project("local/provider-alias")
 b = p.Binary("probe")
 b.Source("main.meh")
 b.LinkFlags("release", "$tmp/providers/real.tbd $tmp/providers/alias.tbd")
 mehk.AddProject(p)
}
MEH
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
export MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND=
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
limit=$(command -v gtimeout || command -v timeout)
build() { "$limit" -k 5 45 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld -o "$tmp/app" "$@"; }
build --force > "$tmp/cold.log" 2>&1 || { cat "$tmp/cold.log" >&2; exit 1; }
build > "$tmp/warm.log" 2>&1 || { cat "$tmp/warm.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/app: up to date (cached)" "$tmp/warm.log"
shasum -a 256 "$tmp/app" > "$tmp/output.sha256"
find "$tmp/cache" -type f -name '*.entry' -exec shasum -a 256 {} + > "$tmp/records.sha256"
rm "$tmp/providers/alias.tbd"
cp "$tmp/providers/real.tbd" "$tmp/providers/alias.tbd"
if build > "$tmp/replaced.log" 2>&1; then cat "$tmp/replaced.log" >&2; exit 1; fi
grep -Fq 'duplicate dynamic library identity' "$tmp/replaced.log"
if grep -Fq "BUILD $tmp/app: up to date (cached)" "$tmp/replaced.log"; then exit 1; fi
shasum -a 256 -c "$tmp/output.sha256" > "$tmp/output.verify.log"
shasum -a 256 -c "$tmp/records.sha256" > "$tmp/records.verify.log"
rm "$tmp/providers/alias.tbd"
ln -s real.tbd "$tmp/providers/alias.tbd"
build > "$tmp/recovered.log" 2>&1 || { cat "$tmp/recovered.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/app: up to date (cached)" "$tmp/recovered.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'ok provider alias identity, failed-link preservation and recovered warm reuse\n'
