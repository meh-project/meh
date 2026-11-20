#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler required}; stdlib=${2:?frozen standard library required}; source_root=${3:-"$root"}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-dynlib-inputs.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Dynlib input artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
cp "$root/tests/toolchain/fixtures/dynlib_inputs/main.meh" "$root/tests/toolchain/fixtures/dynlib_inputs/analyzer.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/dynlib_inputs/contract.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/dynlib_inputs/writer_values.meh" "$tmp/unit/"
{
 printf '@mod mehc\n@inc strings\n'
 sed -n '/^enum TK$/,/^}/p; /^class SType$/,/^}/p' "$source_root/mehc/compiler/a_types.meh"
 sed -n '/^class AbiIdentity$/,/^}/p' "$source_root/mehc/compiler/abi.meh"
 for helper in abiScalarTag abiHandleType abiTypeId abiHandleTypeId abiInterfaceTypeId abiOwnership abiHandleOwnership abiStringOwnership abiErrorOwnership abiContainerKind abiContainerOwnership abiContainerRetain abiContainerRelease abiJsonString; do
  sed -n "/^fn $helper(/,/^}/p" "$source_root/mehc/compiler/abi.meh"
 done
 sed -n '/^fn Hex2(/,/^}/p' "$stdlib/syntax/dump.meh"
 printf 'extend class IrGen\n{\n'
 sed -n '/^[[:space:]]fn abiValueJson(/,/^[[:space:]]}/p' "$source_root/mehc/compiler/abi.meh"
 printf '}\n'
} > "$tmp/unit/actual_writer.meh"
for helper in dynlib_contract dynlib_image; do
 sed 's/^@mod compiler$/@mod mehc/' "$source_root/mehc/compiler/$helper.meh" > "$tmp/unit/$helper.meh"
done
sed 's/^@mod compiler$/@mod mehc/' "$source_root/mehc/compiler/source_inputs.meh" > "$tmp/unit/source_inputs.meh"
# Keep complete production registration and type-ID acquisition; the remaining
# analyser methods require the entire compiler and do not participate here.
sed -e '/^[[:space:]]*\/\/ dynlibPaths returns/,$d' -e 's/^@mod compiler$/@mod mehc/' "$source_root/mehc/compiler/b_dynlib.meh" > "$tmp/unit/dynlib.meh"
printf '}\n' >> "$tmp/unit/dynlib.meh"
{ printf '@mod mehc\n'; sed -n '/^const MehSharedABIVersion:/p; /^const MehRuntimeABIVersion:/p' "$source_root/mehc/compiler/abi.meh"; } > "$tmp/unit/constants.meh"
shared=$(sed -n 's/^const MehSharedABIVersion:int64 = //p' "$source_root/mehc/compiler/abi.meh")
runtime=$(sed -n 's/^const MehRuntimeABIVersion:int64 = //p' "$source_root/mehc/compiler/abi.meh")
for generation in before after; do
 name=Before; if [ "$generation" = after ]; then name=After; fi
 printf '{"schema":"meh-shared-abi/v1","sharedAbi":%s,"requiresRuntimeAbi":%s,"target":"aarch64-apple-darwin","library":"fixture","runtimeDiagnostics":0,"runtimeOwnership":"none","functions":[{"name":"%s","symbol":"%s","abiSymbol":"meh.abi.%s.fixture.%s","ownership":"auto","params":[],"results":[{"kind":"int64","type":"int64","ownership":"value"}]}],"types":[]}' "$shared" "$runtime" "$name" "$name" "$shared" "$name" > "$tmp/contract.json"
 awk '{ printf "%s", $0; for (i=length($0); i<8192; i++) printf " " }' "$tmp/contract.json" > "$tmp/contract.padded"
 mv "$tmp/contract.padded" "$tmp/contract.json"
 value=17; if [ "$generation" = after ]; then value=23; fi
 printf '.text\n.globl _%s\n.globl _meh.abi.%s.fixture.%s\n_%s:\n_meh.abi.%s.fixture.%s:\n mov x0, #%s\n ret\n.section __DATA,__meh_abi\n.incbin "%s/contract.json"\n' "$name" "$shared" "$name" "$name" "$shared" "$name" "$value" "$tmp" > "$tmp/library.s"
 /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/library.s" -o "$tmp/library.o"
 /usr/bin/ld -dylib -syslibroot "$sdk" -lSystem -arch arm64 -platform_version macos 15.0 15.0 -install_name @rpath/libfixture.dylib "$tmp/library.o" -o "$tmp/data/$generation.dylib"
done
# Exercise the actual Windows section spelling through LLVM and a PE linker.
# The payload's virtual extent excludes the PE file-alignment padding.
sed 's/aarch64-apple-darwin/x86_64-pc-windows-msvc/' "$tmp/contract.json" > "$tmp/windows.json"
portable_section=$(sed -n '/fn abiSectionName()/,/^[[:space:]]*}/p' "$source_root/mehc/compiler/abi.meh" | sed -n 's/^[[:space:]]*ret "\([^"]*\)"$/\1/p')
contract_ir()
{
 contract_target=$1; contract_json=$2; contract_section=$3; contract_visibility=$4; contract_output=$5
 contract_size=$(wc -c < "$contract_json" | tr -d ' ')
 {
  printf 'target triple = "%s"\n@meh_abi_descriptor = constant [%s x i8] c"' "$contract_target" "$contract_size"
  od -An -v -tx1 "$contract_json" | tr -d ' \n' | sed 's/../\\&/g'
  printf '", section "%s", align 8\ndefine %si64 @After() { ret i64 23 }\ndefine %si64 @meh.abi.%s.fixture.After() { ret i64 23 }\n' "$contract_section" "$contract_visibility" "$contract_visibility" "$shared"
 } > "$contract_output"
}
contract_ir x86_64-pc-windows-msvc "$tmp/windows.json" "$portable_section" 'dllexport ' "$tmp/windows.ll"
llc=$(command -v llc)
lld_link=$(command -v lld-link)
"$llc" -filetype=obj "$tmp/windows.ll" -o "$tmp/windows.obj"
"$lld_link" /dll /noentry "/out:$tmp/data/windows.dll" "$tmp/windows.obj"
sed 's/aarch64-apple-darwin/x86_64-unknown-linux-gnu/' "$tmp/contract.json" > "$tmp/elf.json"
contract_ir x86_64-unknown-linux-gnu "$tmp/elf.json" "$portable_section" '' "$tmp/elf.ll"
ld_lld=$(command -v ld.lld)
llvm_objcopy=$(command -v llvm-objcopy)
"$llc" -relocation-model=pic -filetype=obj "$tmp/elf.ll" -o "$tmp/elf.o"
"$ld_lld" -shared "$tmp/elf.o" -o "$tmp/data/elf.so"
"$ld_lld" -pie --entry=After --dynamic-linker=/lib64/ld-linux-x86-64.so.2 "$tmp/elf.o" -o "$tmp/data/elf-pie"
"$ld_lld" -pie --entry=After --no-dynamic-linker "$tmp/elf.o" -o "$tmp/data/elf-static-pie"
"$llvm_objcopy" --rename-section .mehabi=.data.meh.abi "$tmp/data/elf.so" "$tmp/data/elf-legacy.so"
"$llvm_objcopy" --add-section ".data.meh.abi=$tmp/elf.json" "$tmp/data/elf.so" "$tmp/data/elf-duplicate.so"
mkdir "$tmp/link-unit"
cp "$tmp/unit/analyzer.meh" "$tmp/unit/dynlib.meh" "$tmp/unit/source_inputs.meh" "$tmp/unit/constants.meh" "$tmp/link-unit/"
cp "$tmp/unit/dynlib_contract.meh" "$tmp/unit/dynlib_image.meh" "$tmp/link-unit/"
cp "$root/tests/toolchain/fixtures/dynlib_inputs/link.meh" "$tmp/link-unit/main.meh"
cp "$root/tests/toolchain/fixtures/dynlib_inputs/search.meh" "$tmp/link-unit/search_test.meh"
sed '/^@inc compiler$/d' "$source_root/mehc/darwin_library_inputs.meh" > "$tmp/link-unit/library_inputs.meh"
cp "$source_root/mehc/darwin_object_inputs.meh" "$tmp/link-unit/object_inputs.meh"
{ printf '@mod mehc\n@inc os\n@inc io\n'; sed -n '/^const buildCacheRecordMaxLimit:/p; /^fn readExactBuildBytes(/,/^}/p; /^fn readBuildCacheBytes(/,/^}/p' "$source_root/mehc/build_cache_record.meh"; } > "$tmp/link-unit/artifact_reader.meh"
cp "$source_root/mehc/darwin_search_inputs.meh" "$tmp/link-unit/search_inputs.meh"
{ printf '@mod mehc\n@inc strings\n'; sed -n '/^fn darwinProviderNumber(/,/^}/p; /^fn darwinProviderHasParentPath(/,/^}/p' "$source_root/mehc/darwin_provider_identity.meh"; } > "$tmp/link-unit/argument_roles.meh"
{ printf '@mod mehc\n@inc os\n@inc macholink\n'; sed -n '/^fn ensureDarwinInputFiles(/,/^}/p; /^fn readProviderImage(/,/^}/p; /^fn providerInputPath(/,/^}/p; /^fn cacheLinkInputsComplete(/,/^}/p' "$source_root/mehc/build_link_inputs.meh"; } > "$tmp/link-unit/provider_inputs.meh"
printf '.text\n.globl _main\n_main:\n stp x29, x30, [sp, #-16]!\n mov x29, sp\n bl _Before\n ldp x29, x30, [sp], #16\n ret\n' > "$tmp/consumer.s"
/usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/consumer.s" -o "$tmp/data/consumer.o"
for value in 17 23; do
 printf '.text\n.globl _Before\n_Before: mov x0, #%s\n ret\n' "$value" > "$tmp/search-input.s"
 /usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/search-input.s" -o "$tmp/search-input.o"
 /usr/bin/ar -rcs "$tmp/data/search-$value.a" "$tmp/search-input.o"
done
mkdir "$tmp/cli-source"
printf '@dynlib "%s/data/current.dylib"\nextern fn Before() int64\nfn main() int64 { ret Before() }\n' "$tmp" > "$tmp/cli-source/main.meh"
cat > "$tmp/selected linker" <<'LINK'
#!/bin/sh
printf '%s\n' "$@" > "$MEH_DYNLIB_LINK_ARGS"
/bin/mv "$MEH_DYNLIB_MUTATE_PATH" "$MEH_DYNLIB_BACKUP"
/bin/cp "$MEH_DYNLIB_REPLACEMENT" "$MEH_DYNLIB_MUTATE_PATH"
exec /usr/bin/ld "$@"
LINK
chmod +x "$tmp/selected linker"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/link-unit"
find "$tmp/unit" "$tmp/link-unit" "$tmp/cli-source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK
for backend in ${MEH_DYNLIB_INPUT_BACKENDS-native llvm}; do
 selection=; linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=/usr/bin/ld; fi
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" --force -o "$tmp/test" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
 MEH_LEAK=1 MEH_DYNLIB_INPUT_ROOT="$tmp/data" "$limit" -k 2 20 "$tmp/test" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
 cat "$tmp/$backend.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
done
if [ "${MEH_DYNLIB_INPUT_LINK:-1}" = 1 ]; then
 MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/link-unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld --force -o "$tmp/link-test" > "$tmp/link.build.log" 2>&1 || { cat "$tmp/link.build.log" >&2; exit 1; }
 MEH_LEAK=1 MEH_DYNLIB_INPUT_ROOT="$tmp/data" MEH_DYNLIB_INPUT_SDK="$sdk" "$limit" -k 2 20 "$tmp/link-test" > "$tmp/link.run.log" 2>&1 || { cat "$tmp/link.run.log" >&2; exit 1; }
 cat "$tmp/link.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/link.run.log"
 actual=0; "$limit" -k 2 10 "$tmp/data/consumer" || actual=$?
 [ "$actual" = 17 ] || { printf 'Held library executable returned %s, expected 17\n' "$actual" >&2; exit 1; }
 actual=0; "$limit" -k 2 10 "$tmp/data/consumer-external" || actual=$?
 [ "$actual" = 17 ] || { printf 'External held library executable returned %s, expected 17\n' "$actual" >&2; exit 1; }
fi
if [ "${MEH_DYNLIB_INPUT_CLI:-1}" = 1 ]; then
 build_cached_dynlib_probe() {
  MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/cli-source/main.meh" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker /usr/bin/ld -o "$image" > "$tmp/cache.log" 2>&1 || { cat "$tmp/cache.log" >&2; exit 1; }
 }
 export MEH_DYNLIB_MUTATE_PATH="$tmp/data/current.dylib" MEH_DYNLIB_BACKUP="$tmp/data/current.saved" MEH_DYNLIB_REPLACEMENT="$tmp/data/after.dylib" MEH_DYNLIB_LINK_ARGS="$tmp/arguments"
 for backend in ${MEH_DYNLIB_CLI_BACKENDS:-native llvm}; do
  selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
  cp -p "$tmp/data/before.dylib" "$tmp/data/current.dylib"
  rm -f "$tmp/data/current.saved" "$tmp/arguments"
  MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-cli-$backend" "$limit" -k 5 90 "$compiler" build "$tmp/cli-source/main.meh" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/selected linker" -o "$tmp/cli-$backend" > "$tmp/cli-$backend.log" 2>&1 || { cat "$tmp/cli-$backend.log" >&2; exit 1; }
  grep -Eq '/provider-[0-9]+\.dylib$' "$tmp/arguments" || { printf 'selected linker did not receive a private validated image\n' >&2; exit 1; }
  sed -n '\|/provider-[0-9][0-9]*\.dylib$|p' "$tmp/arguments" > "$tmp/private-dylibs"
  while IFS= read -r private; do
   [ ! -e "$private" ] || { printf 'private linker image was not cleaned\n' >&2; exit 1; }
  done < "$tmp/private-dylibs"
  cmp "$tmp/data/current.dylib" "$tmp/data/after.dylib"
  mv "$tmp/data/current.saved" "$tmp/data/current.dylib"
  cp -p "$tmp/data/before.dylib" "$tmp/data/libfixture.dylib"
  actual=0; "$limit" -k 2 10 "$tmp/cli-$backend" || actual=$?
  [ "$actual" = 17 ] || { printf 'CLI held-library executable returned %s\n' "$actual" >&2; exit 1; }
  if [ -d "$tmp/cache-cli-$backend" ]; then
   entry=$(find "$tmp/cache-cli-$backend" -name "cli-$backend.entry" -type f -print)
   [ -z "$entry" ] || { printf 'custom linker published an executable cache entry\n' >&2; exit 1; }
  fi
  # The mutation wrapper is deliberately opaque to tool attestation. Use the
  # normal Apple linker for the separate unchanged-input reuse control.
  cache="$tmp/cache-warm-$backend"; image="$tmp/cached-$backend"
  build_cached_dynlib_probe
  entry=$(find "$cache" -name "cached-$backend.entry" -type f -print)
  [ -f "$entry" ] || { printf 'missing dynlib executable cache entry\n' >&2; exit 1; }
  shasum -a 256 "$entry" > "$tmp/cli-entry.sha256"
  stat -f '%i %m %c %z' "$entry" > "$tmp/cli-entry.stat"
  build_cached_dynlib_probe
  grep -Fq "BUILD $image: up to date (cached)" "$tmp/cache.log" || { cat "$tmp/cache.log" >&2; exit 1; }
  shasum -a 256 -c "$tmp/cli-entry.sha256" > "$tmp/cli-entry-check.log"
  stat -f '%i %m %c %z' "$entry" > "$tmp/cli-entry-after.stat"
  cmp "$tmp/cli-entry.stat" "$tmp/cli-entry-after.stat"
  actual=0; "$limit" -k 2 10 "$image" || actual=$?
  [ "$actual" = 17 ] || { printf 'Cached dynlib executable returned %s, expected 17\n' "$actual" >&2; exit 1; }
  printf 'Held @dynlib CLI: %s replacement during external linking and unchanged warm reuse passed\n' "$backend"
 done
fi
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
