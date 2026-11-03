#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
work=$(mktemp -d /tmp/meh-tool-generation.XXXXXX)
watcher=
cleanup() {
 status=$?
 if [ -n "$watcher" ]; then kill "$watcher" 2>/dev/null || true; wait "$watcher" 2>/dev/null || true; fi
 if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Tool generation artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$work/source" "$work/sdk/usr/bin"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
real_strip=$(/usr/bin/xcrun --find strip)
ln -s "$sdk/usr/lib" "$work/sdk/usr/lib"
ln -s "$sdk/System" "$work/sdk/System"
cp "$sdk/SDKSettings.json" "$work/sdk/SDKSettings.json"
printf 'fn main() int64 { ret 17 }\n' > "$work/source/main.meh"
printf '.text\n.globl _main\n_main: mov x0, #23\n ret\n' > "$work/changed.s"
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$work/changed.s" -o "$work/changed.o"
/usr/bin/ld -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$work/changed.o" -o "$work/changed-image"
cat > "$work/good-strip" <<'STRIP'
#!/bin/sh
exec "$MEH_GENERATION_REAL_STRIP" "$@"
STRIP
cat > "$work/bad-strip" <<'STRIP'
#!/bin/sh
for image; do :; done
/bin/cp "$MEH_GENERATION_IMAGE" "$image"
/bin/chmod 755 "$image"
STRIP
chmod +x "$work/good-strip" "$work/bad-strip"
cp -p "$work/good-strip" "$work/sdk/usr/bin/strip"
cat > "$work/linker" <<'LD'
#!/bin/sh
: > "$MEH_GENERATION_READY"
while [ ! -f "$MEH_GENERATION_RELEASE" ]; do /bin/sleep 0.02; done
exec /usr/bin/ld "$@"
LD
chmod +x "$work/linker"
export MEH_GENERATION_REAL_STRIP="$real_strip" MEH_GENERATION_IMAGE="$work/changed-image" MEH_GENERATION_READY="$work/ready" MEH_GENERATION_RELEASE="$work/release"
find "$work/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$work/frozen.sha256"
shasum -a 256 "$compiler" "$work/good-strip" "$work/bad-strip" "$work/linker" >> "$work/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
(
 count=0
 while [ ! -f "$work/ready" ]; do
  count=$((count + 1)); [ "$count" -lt 3000 ] || exit 2
  /bin/sleep 0.02
 done
 cp -p "$work/bad-strip" "$work/sdk/usr/bin/strip"
 : > "$work/release"
) &
watcher=$!
build() {
 MEH_BACKEND= MEH_CACHE_DIR="$work/cache" "$limit" -k 5 90 "$compiler" build "$work/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip always --sysroot "$work/sdk" --linker "$work/linker" -o "$work/program"
}
build > "$work/changed.log" 2>&1 || { cat "$work/changed.log"; exit 1; }
wait "$watcher"; watcher=
status=0; "$work/program" || status=$?
[ "$status" = 23 ] || { printf 'replacement strip result was %s, expected 23\n' "$status" >&2; exit 1; }
find "$work/cache" -name program.entry -type f > "$work/entries"
[ ! -s "$work/entries" ] || { printf 'changed tools published an earlier identity\n' >&2; exit 1; }
cp -p "$work/good-strip" "$work/sdk/usr/bin/strip"
build > "$work/restored.log" 2>&1 || { cat "$work/restored.log"; exit 1; }
status=0; "$work/program" || status=$?
[ "$status" = 17 ] || { cat "$work/restored.log"; printf 'restored tool returned stale value %s, expected 17\n' "$status" >&2; exit 1; }
build > "$work/warm.log" 2>&1 || { cat "$work/warm.log"; exit 1; }
grep -Fq "BUILD $work/program: up to date (cached)" "$work/warm.log"
shasum -a 256 -c "$work/frozen.sha256" > "$work/frozen.verify.log"
printf 'Tool generation: changed tools prevent publication; restored tools rebuild and reuse correctly\n'
