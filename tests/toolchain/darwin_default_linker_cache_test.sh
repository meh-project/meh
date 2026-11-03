#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d /tmp/meh-default-linker.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Default linker artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
real_linker=$(/usr/bin/xcrun --find ld)
real_toolchain=${real_linker%/usr/bin/ld}
toolchain="$tmp/Selected tools.xctoolchain"
mkdir -p "$tmp/source" "$toolchain/usr/bin"
ln -s "$real_toolchain/usr/lib" "$toolchain/usr/lib"
for tool in "$real_toolchain"/usr/bin/*; do
 [ "${tool##*/}" = ld ] || ln -s "$tool" "$toolchain/usr/bin/${tool##*/}"
done
printf 'fn main() int64 { ret 17 }\n' > "$tmp/source/main.meh"
cat > "$tmp/good-linker" <<'SH'
#!/bin/sh
printf 'selected default linker\n' >> "$MEH_DEFAULT_LINKER_LOG"
exec "$MEH_DEFAULT_REAL_LINKER" "$@"
SH
cat > "$tmp/bad-linker" <<'SH'
#!/bin/sh
printf 'selected default linker deliberately failed\n' >&2
exit 23
SH
chmod +x "$tmp/good-linker" "$tmp/bad-linker"
cp -p "$tmp/good-linker" "$toolchain/usr/bin/ld"
export TOOLCHAINS="$toolchain" MEH_DEFAULT_REAL_LINKER="$real_linker" MEH_DEFAULT_LINKER_LOG="$tmp/calls"
limit=$(command -v gtimeout || command -v timeout)
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/good-linker" "$tmp/bad-linker" >> "$tmp/frozen.sha256"
unset MEH_LEAK
build() {
 MEH_BACKEND="$selection" CC=/__meh_unused_cc_missing__ CXX=/__meh_unused_cxx_missing__ MEH_CACHE_DIR="$tmp/cache-$backend" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never -o "$output" "$@"
}
for backend in ${MEH_DEFAULT_LINKER_BACKENDS:-native llvm}; do
 selection=; [ "$backend" = native ] || selection=llvm
 cp -p "$tmp/good-linker" "$toolchain/usr/bin/ld"
 output="$tmp/program-$backend"
 rm -f "$tmp/calls"
 for pass in cold warm; do
  build > "$tmp/$backend-$pass.log" 2>&1 || { cat "$tmp/$backend-$pass.log" >&2; exit 1; }
  status=0; "$output" || status=$?
  [ "$status" = 17 ]
  if [ "$pass" = cold ]; then
   [ -s "$tmp/calls" ] || { printf 'configured default linker was ignored\n' >&2; exit 1; }
   rm "$tmp/calls"
  else
   grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-$pass.log"
   [ ! -e "$tmp/calls" ]
  fi
 done
 find "$tmp/cache-$backend" -name "program-$backend.entry" -type f > "$tmp/entries"
 [ "$(wc -l < "$tmp/entries" | tr -d ' ')" = 1 ]
 while IFS= read -r entry; do shasum -a 256 "$entry"; done < "$tmp/entries" > "$tmp/entry.sha256"
 shasum -a 256 "$output" > "$tmp/image.sha256"
 cp -p "$tmp/bad-linker" "$toolchain/usr/bin/ld"
 if build > "$tmp/$backend-changed.log" 2>&1; then printf 'changed default linker reused an old successful image\n' >&2; exit 1; fi
 grep -Fq 'selected default linker deliberately failed' "$tmp/$backend-changed.log"
 shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry.verify.log"
 shasum -a 256 -c "$tmp/image.sha256" > "$tmp/image.verify.log"
 default_output=$output; output="$tmp/explicit-$backend"
 build --linker "$real_linker" > "$tmp/$backend-explicit.log" 2>&1 || { cat "$tmp/$backend-explicit.log" >&2; exit 1; }
 status=0; "$output" || status=$?
 [ "$status" = 17 ]
 output=$default_output
 cp -p "$tmp/good-linker" "$toolchain/usr/bin/ld"
 rm -f "$tmp/calls"
 build > "$tmp/$backend-recovery.log" 2>&1 || { cat "$tmp/$backend-recovery.log" >&2; exit 1; }
 grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-recovery.log"
 [ ! -e "$tmp/calls" ]
 shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry.verify.log"
 printf 'Default linker: %s selected tool, invalidation, explicit override and recovery passed\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
