#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d /tmp/meh-explicit-archive.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Explicit archive artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
limit=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/source" "$tmp/providers with spaces"
for value in 17 23; do
 printf '.text\n.globl _fixtureValue\n_fixtureValue: mov x0, #%s\n ret\n' "$value" > "$tmp/archive-input.s"
 /usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/archive-input.s" -o "$tmp/value.o"
 /usr/bin/ar -rcs "$tmp/value-$value.a" "$tmp/value.o"
done
archive="$tmp/providers with spaces/libfixture.a"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
mkdir -p "$tmp/sdk/opt/selected"
ln -s "$sdk/usr" "$tmp/sdk/usr"
ln -s "$sdk/System" "$tmp/sdk/System"
cp "$sdk/SDKSettings.json" "$tmp/sdk/SDKSettings.json"
cp "$sdk/SDKSettings.plist" "$tmp/sdk/SDKSettings.plist"
cp "$sdk/Entitlements.plist" "$tmp/sdk/Entitlements.plist"
mkdir "$tmp/expected-sdk"
cp "$tmp/sdk/SDKSettings.json" "$tmp/sdk/SDKSettings.plist" "$tmp/sdk/Entitlements.plist" "$tmp/expected-sdk/"
printf '{"Version":"99.0"}\n' > "$tmp/replacement-settings.json"
printf 'changed SDK configuration\n' > "$tmp/replacement-settings.plist"
printf 'extern fn fixtureValue() int64\nfn main() int64 { ret fixtureValue() }\n' > "$tmp/source/main.meh"
cat > "$tmp/selected linker" <<'LINK'
#!/bin/sh
for argument; do
 if [ "$argument" = -o ]; then
  printf '%s\n' "$@" > "$MEH_ARCHIVE_ARGUMENTS"
  /bin/cp "$MEH_ARCHIVE_REPLACEMENT" "$MEH_ARCHIVE_PATH"
  if [ -n "${MEH_ARCHIVE_SDK_SOURCE:-}" ]; then
   /bin/cp "$MEH_ARCHIVE_SDK_JSON_REPLACEMENT" "$MEH_ARCHIVE_SDK_SOURCE/SDKSettings.json"
   /bin/cp "$MEH_ARCHIVE_SDK_PLIST_REPLACEMENT" "$MEH_ARCHIVE_SDK_SOURCE/SDKSettings.plist"
  fi
  break
 fi
done
if [ -n "${MEH_ARCHIVE_SDK_SOURCE:-}" ]; then
 previous=
 for argument; do
  if [ "$previous" = -syslibroot ]; then
   for name in SDKSettings.json SDKSettings.plist Entitlements.plist; do
    if ! /usr/bin/cmp -s "$argument/$name" "$MEH_ARCHIVE_SDK_EXPECTED/$name"; then
     printf 'selected linker: captured SDK metadata differs: %s\n' "$name" >&2
     exit 64
    fi
   done
  fi
  previous=$argument
 done
fi
exec "${MEH_ARCHIVE_LINKER:-/usr/bin/ld}" "$@"
LINK
chmod +x "$tmp/selected linker"
export MEH_ARCHIVE_PATH="$archive" MEH_ARCHIVE_REPLACEMENT="$tmp/value-23.a" MEH_ARCHIVE_ARGUMENTS="$tmp/arguments"
unset MEH_LEAK
dwarfdump=$(/usr/bin/xcrun --find dwarfdump)
build_pass() {
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend-$form" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --profile release --strip never $debug_options $sdk_options --linker "$tmp/selected linker" -o "$output"
}
restore_sdk() { cp "$tmp/expected-sdk/SDKSettings.json" "$tmp/expected-sdk/SDKSettings.plist" "$tmp/expected-sdk/Entitlements.plist" "$tmp/sdk/"; }
for form in ${MEH_EXPLICIT_ARCHIVE_FORMS:-plain force search sdksearch sdkconfig debug}; do
 passes='cold warm'; debug_options=; sdk_options=
 archive="$tmp/providers with spaces/libfixture.a"
 unset MEH_ARCHIVE_SDK_SOURCE
 if [ "$form" = sdksearch ] || [ "$form" = sdkconfig ]; then archive="$tmp/sdk/opt/selected/libfixture.a"; sdk_options="--sysroot $tmp/sdk"; fi
 if [ "$form" = sdkconfig ]; then
  export MEH_ARCHIVE_SDK_SOURCE="$tmp/sdk" MEH_ARCHIVE_SDK_EXPECTED="$tmp/expected-sdk" MEH_ARCHIVE_SDK_JSON_REPLACEMENT="$tmp/replacement-settings.json" MEH_ARCHIVE_SDK_PLIST_REPLACEMENT="$tmp/replacement-settings.plist"
 fi
 export MEH_ARCHIVE_PATH="$archive"
 if [ "$form" = debug ]; then passes=cold; debug_options='--debug-info --opt debug'; fi
 flag="'$archive'"; if [ "$form" = force ]; then flag="-Wl,-force_load,'$archive'"; fi
 if [ "$form" = search ]; then flag="-L '$tmp/providers with spaces' -lfixture"; fi
 if [ "$form" = sdksearch ] || [ "$form" = sdkconfig ]; then flag="-L /opt/selected -lfixture"; fi
 cat > "$tmp/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
 p = mehk.Project("local/explicit-archive")
 b = p.Binary("probe")
 b.Source("main.meh")
 b.LinkFlags("release", "$flag")
 mehk.AddProject(p)
}
MEH
 find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
 shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
 for backend in ${MEH_EXPLICIT_ARCHIVE_BACKENDS:-native llvm}; do
  selection=; [ "$backend" = native ] || selection=llvm
  restore_sdk
  cp -p "$tmp/value-17.a" "$archive"
  output="$tmp/$backend-$form"
  for pass in $passes; do
   build_pass > "$tmp/$backend-$form-$pass.log" 2>&1 || { cat "$tmp/$backend-$form-$pass.log" >&2; exit 1; }
   actual=0; "$limit" -k 2 10 "$output" || actual=$?
   [ "$actual" = 17 ] || { printf '%s/%s/%s consumed replacement archive: returned %s, expected 17\n' "$backend" "$form" "$pass" "$actual" >&2; exit 1; }
   if [ "$pass" = cold ]; then
    cmp "$archive" "$tmp/value-23.a"
    if [ "$form" = search ] || [ "$form" = sdksearch ] || [ "$form" = sdkconfig ]; then
     grep -Fq '/directories/' "$tmp/arguments"
     sed -n '\|/directories/|p' "$tmp/arguments" > "$tmp/private-paths"
    else
     grep -Eq '/inputs/.*\.a$' "$tmp/arguments"
     sed -n '\|/inputs/.*\.a$|p' "$tmp/arguments" > "$tmp/private-paths"
    fi
    while IFS= read -r private; do
     [ ! -e "$private" ] || { printf 'private archive was not cleaned: %s\n' "$private" >&2; exit 1; }
    done < "$tmp/private-paths"
    if [ "$form" = debug ]; then
     "$limit" -k 2 15 "$dwarfdump" --verify "$output.dSYM" > "$tmp/$backend-debug.verify" 2>&1 || { cat "$tmp/$backend-debug.verify" >&2; exit 1; }
     "$dwarfdump" --debug-line "$output.dSYM" > "$tmp/$backend-debug.lines"
     grep -Fq 'archive-input.s' "$tmp/$backend-debug.lines"
     continue
    fi
    cp -p "$tmp/value-17.a" "$archive"
    restore_sdk
    "$limit" -k 2 20 /usr/bin/dsymutil "$output" -o "$output.late.dSYM" > "$tmp/$backend-$form-late.log" 2>&1 || { cat "$tmp/$backend-$form-late.log" >&2; exit 1; }
    "$dwarfdump" --debug-line "$output.late.dSYM" > "$tmp/$backend-$form-late.lines"
    grep -Fq 'archive-input.s' "$tmp/$backend-$form-late.lines"
    rm "$tmp/arguments"
    find "$tmp/cache-$backend-$form" -name "$backend-$form.entry" -type f -exec cp {} "$tmp/first-$backend-$form.entry" \;
    find "$tmp/cache-$backend-$form" -name '*.entry' -type f -exec shasum -a 256 {} + > "$tmp/cache.sha256"
    find "$tmp/cache-$backend-$form" -name '*.entry' -type f -exec stat -f '%N %i %m %c %z' {} + | sort > "$tmp/cache.stat"
   else
    if ! grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-$form-$pass.log"; then
     cat "$tmp/$backend-$form-$pass.log" >&2
     printf 'expected unchanged warm reuse; first identity: ' >&2
     sed -n '2p' "$tmp/first-$backend-$form.entry" >&2
     exit 1
    fi
    [ ! -e "$tmp/arguments" ]
    shasum -a 256 -c "$tmp/cache.sha256" > "$tmp/cache.verify.log"
    find "$tmp/cache-$backend-$form" -name '*.entry' -type f -exec stat -f '%N %i %m %c %z' {} + | sort > "$tmp/cache.after.stat"
    cmp "$tmp/cache.stat" "$tmp/cache.after.stat"
   fi
  done
  if [ "$form" = sdkconfig ]; then
   shasum -a 256 "$output" > "$tmp/image.sha256"
   cp "$tmp/replacement-settings.plist" "$tmp/sdk/SDKSettings.plist"
   rm -f "$tmp/arguments"
   if build_pass > "$tmp/$backend-sdk-metadata-failure.log" 2>&1; then
    printf 'changed SDK metadata reused the prior image\n' >&2; exit 1
   fi
   grep -Fq 'selected linker: captured SDK metadata differs: SDKSettings.plist' "$tmp/$backend-sdk-metadata-failure.log"
   [ -f "$tmp/arguments" ]
   shasum -a 256 -c "$tmp/image.sha256" > "$tmp/image.verify.log"
   shasum -a 256 -c "$tmp/cache.sha256" > "$tmp/cache.verify.log"
   restore_sdk; cp -p "$tmp/value-17.a" "$archive"; rm "$tmp/arguments"
   build_pass > "$tmp/$backend-sdk-recovery.log" 2>&1 || { cat "$tmp/$backend-sdk-recovery.log" >&2; exit 1; }
   grep -Fq "BUILD $output: up to date (cached)" "$tmp/$backend-sdk-recovery.log"
   [ ! -e "$tmp/arguments" ]
   shasum -a 256 -c "$tmp/cache.sha256" > "$tmp/cache.verify.log"
  fi
  if [ "$form" = debug ]; then
   printf 'Explicit archive: %s debug maps survive through dSYM generation\n' "$backend"
  else
   printf 'Explicit archive: %s/%s held generation and unchanged warm reuse passed\n' "$backend" "$form"
  fi
 done
 shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
done
