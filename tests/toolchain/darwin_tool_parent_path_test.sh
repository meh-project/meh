#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d /tmp/meh-tool-parent.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Tool parent-path artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/source" "$tmp/logical tools" "$tmp/physical tools/child"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/source/main.meh"
cat > "$tmp/physical tools/chosen-linker" <<'SH'
#!/bin/sh
printf '%s\n' "$0" > "$MEH_PARENT_TOOL_LOG"
exec /usr/bin/ld "$@"
SH
cat > "$tmp/logical tools/chosen-linker" <<'SH'
#!/bin/sh
printf 'incorrect lexically cleaned tool selected\n' >&2
exit 23
SH
chmod +x "$tmp/physical tools/chosen-linker" "$tmp/logical tools/chosen-linker"
ln -s "$tmp/physical tools/child" "$tmp/logical tools/jump"
export MEH_PARENT_TOOL_LOG="$tmp/tool.log"
"$tmp/logical tools/jump/../chosen-linker" -v > "$tmp/reference.log" 2>&1
rm "$tmp/tool.log"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/physical tools/chosen-linker" "$tmp/logical tools/chosen-linker" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
for form in absolute relative name; do
 linker="$tmp/logical tools/jump/../chosen-linker"
 if [ "$form" = relative ]; then linker='logical tools/jump/../chosen-linker'; fi
 if [ "$form" = name ]; then linker=chosen-linker; fi
 output="$tmp/program-$form"
 for pass in cold warm; do
  (cd "$tmp"; PATH="$tmp/logical tools/jump/..:$PATH" MEH_BACKEND= CC=/__meh_unused_cc_missing__ CXX=/__meh_unused_cxx_missing__ MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$linker" -o "$output") > "$tmp/$form-$pass.log" 2>&1 || { cat "$tmp/$form-$pass.log" >&2; exit 1; }
  status=0; "$output" || status=$?
  [ "$status" = 17 ]
  if [ "$pass" = cold ]; then
   grep -Fq 'jump/../chosen-linker' "$tmp/tool.log"
   rm "$tmp/tool.log"
  else
   grep -Fq "BUILD $output: up to date (cached)" "$tmp/$form-$pass.log"
   [ ! -e "$tmp/tool.log" ]
  fi
 done
 printf 'Tool parent paths: %s physical selection and warm reuse passed\n' "$form"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
