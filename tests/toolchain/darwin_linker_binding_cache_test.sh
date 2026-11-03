#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d /tmp/meh-linker-binding.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Linker binding artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source" "$tmp/first" "$tmp/second" "$tmp/tool paths"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/source/main.meh"
cat > "$tmp/first/wrapper" <<'SH'
#!/bin/sh
binding=$(/usr/bin/readlink "$0") || exit 65
case "$binding" in
 */second/*) printf 'selected linker binding deliberately failed\n' >&2; exit 23 ;;
esac
printf '%s\n' "$@" > "$MEH_BINDING_ARGUMENTS"
exec /usr/bin/ld "$@"
SH
chmod +x "$tmp/first/wrapper"
cp -p "$tmp/first/wrapper" "$tmp/second/wrapper"
cmp "$tmp/first/wrapper" "$tmp/second/wrapper"
linker="$tmp/tool paths/selected linker"
ln -s "$tmp/first/wrapper" "$linker"
export MEH_BINDING_ARGUMENTS="$tmp/arguments"
limit=$(command -v gtimeout || command -v timeout)
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/first/wrapper" "$tmp/second/wrapper" >> "$tmp/frozen.sha256"
unset MEH_LEAK
build() {
 MEH_BACKEND= CC=/__meh_unused_cc_missing__ CXX=/__meh_unused_cxx_missing__ MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$linker" -o "$tmp/program"
}
for pass in cold warm; do
 build > "$tmp/$pass.log" 2>&1 || { cat "$tmp/$pass.log" >&2; exit 1; }
 status=0; "$tmp/program" || status=$?
 [ "$status" = 17 ]
 if [ "$pass" = cold ]; then
  [ -f "$tmp/arguments" ]; rm "$tmp/arguments"
 else
  grep -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/$pass.log"
  [ ! -e "$tmp/arguments" ]
 fi
done
find "$tmp/cache" -name program.entry -type f > "$tmp/entries"
[ "$(wc -l < "$tmp/entries" | tr -d ' ')" = 1 ]
while IFS= read -r entry; do shasum -a 256 "$entry"; done < "$tmp/entries" > "$tmp/entry.sha256"
shasum -a 256 "$tmp/program" > "$tmp/image.sha256"
ln -s "$tmp/second/wrapper" "$tmp/rebound"
mv -f "$tmp/rebound" "$linker"
status=0; "$linker" -v > "$tmp/reference.log" 2>&1 || status=$?
[ "$status" = 23 ] && grep -Fq 'selected linker binding deliberately failed' "$tmp/reference.log"
if build > "$tmp/rebound.log" 2>&1; then
 printf 'same-byte linker rebinding reused an old successful image\n' >&2; exit 1
fi
grep -Fq 'selected linker binding deliberately failed' "$tmp/rebound.log"
shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry.verify.log"
shasum -a 256 -c "$tmp/image.sha256" > "$tmp/image.verify.log"
ln -s "$tmp/first/wrapper" "$tmp/restored"
mv -f "$tmp/restored" "$linker"
rm -f "$tmp/arguments"
build > "$tmp/recovery.log" 2>&1 || { cat "$tmp/recovery.log" >&2; exit 1; }
grep -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/recovery.log"
[ ! -e "$tmp/arguments" ]
shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry.verify.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Linker binding: same-byte retarget invalidation, explicit failure and warm recovery passed\n'
