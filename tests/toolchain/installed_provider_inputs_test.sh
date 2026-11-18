#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh static compiler required}; stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
runtime_abi=$(awk '/^const MehRuntimeABIVersion:int64 = / { print $NF }' "$root/mehc/compiler/abi.meh")
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-installed-inputs.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Installed input artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
limit=$(command -v gtimeout || command -v timeout)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
mkdir "$tmp/providers" "$tmp/reference"
for generation in before after; do
 cat > "$tmp/provider.s" <<ASM
.text
.globl _mehfn.MehRuntimeDiagnosticsABI$runtime_abi
_mehfn.MehRuntimeDiagnosticsABI$runtime_abi: mov x0, #$runtime_abi
 ret
.globl _mehfn.MehRuntimeABI
_mehfn.MehRuntimeABI: mov x0, #$runtime_abi
 ret
.globl _mehfn.MehCompilerABI
_mehfn.MehCompilerABI: mov x0, #9
 ret
.globl _mehfn.MehRuntimeDiagnostics
.globl _mehfn.MehRuntimeDiagnosticsAuto
_mehfn.MehRuntimeDiagnostics:
_mehfn.MehRuntimeDiagnosticsAuto: mov x0, #0
 ret
.globl _mehfn.runtimeSetArgs
.globl _mehfn.runtimeSetEnvironment
_mehfn.runtimeSetArgs:
_mehfn.runtimeSetEnvironment: ret
.globl _mehfn.runtimeAbort
_mehfn.runtimeAbort: mov x0, #86
 b _exit
ASM
 if [ "$generation" = before ]; then
  printf '.globl _mehfn.WorkerCount\n_mehfn.WorkerCount: mov x0, #8\n ret\n' >> "$tmp/provider.s"
 fi
 /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/provider.s" -o "$tmp/provider.o"
 /usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -install_name @rpath/libmeh_runtime.dylib -o "$tmp/reference/$generation.dylib" "$tmp/provider.o" -lSystem
 done
for generation in before after; do
 cat > "$tmp/std.s" <<ASM
.text
.globl _meh_std.MehStdDiagnosticsABI$runtime_abi
_meh_std.MehStdDiagnosticsABI$runtime_abi: mov x0, #$runtime_abi
 ret
.globl _meh_std.MehStdABI
_meh_std.MehStdABI: mov x0, #9
 ret
.globl _meh_std.MehStdDiagnostics
.globl _meh_std.MehStdDiagnosticsAuto
_meh_std.MehStdDiagnostics:
_meh_std.MehStdDiagnosticsAuto: mov x0, #0
 ret
ASM
 if [ "$generation" = before ]; then
  printf '.globl _mehfn.math.Sqrt\n_mehfn.math.Sqrt: fmov d0, #8.0\n ret\n' >> "$tmp/std.s"
 fi
 /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/std.s" -o "$tmp/std.o"
 /usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -install_name @rpath/libmeh_std.dylib -o "$tmp/reference/std-$generation.dylib" "$tmp/std.o" -needed_library "$tmp/reference/before.dylib" -lSystem
done
cat > "$tmp/query-stdlib.meh" <<'MEH'
@inc math
fn main() int64 { ret int(math.Sqrt(81.0)) }
MEH
cat > "$tmp/query.meh" <<'MEH'
@inc runtime
fn main() int64 { ret runtime.WorkerCount() }
MEH
if [ "${MEH_INSTALLED_INPUT_FOREIGN:-0}" = 1 ]; then
 printf 'long long Probe(void) { return 0; }\n' > "$tmp/foreign.c"
 for source in "$tmp/query.meh" "$tmp/query-stdlib.meh"; do
  printf '\nextern fn Probe() int64\n@impl c Probe "foreign.c"\n' >> "$source"
  sed 's/ret runtime.WorkerCount()/ret runtime.WorkerCount() + Probe()/; s/ret int(math.Sqrt(81.0))/ret int(math.Sqrt(81.0)) + Probe()/' "$source" > "$source.new"
  mv "$source.new" "$source"
 done
fi
install_provider() {
 reference=$1; name=$2
 rm -f "$tmp/providers/libmeh_$name.dylib"
 if [ "${MEH_INSTALLED_INPUT_SYMLINK:-0}" = 1 ]; then
  cp -p "$reference" "$tmp/providers/physical-$name.blob"
  ln -s "physical-$name.blob" "$tmp/providers/libmeh_$name.dylib"
 else
  cp -p "$reference" "$tmp/providers/libmeh_$name.dylib"
 fi
}
cat > "$tmp/selected linker" <<'LINK'
#!/bin/sh
printf '%s\n' "$@" > "$MEH_PROVIDER_ARGUMENTS"
for argument; do
 case "$argument" in
  */provider-*.dylib)
   if ! cmp -s "$argument" "$MEH_PROVIDER_ORIGINAL"; then continue; fi
   printf '%s\n' "$argument" > "$MEH_PROVIDER_COPY"
   break ;;
 esac
 done
/bin/mv "$MEH_PROVIDER_ORIGINAL" "$MEH_PROVIDER_SAVED"
/bin/cp "$MEH_PROVIDER_REPLACEMENT" "$MEH_PROVIDER_ORIGINAL"
exec /usr/bin/ld "$@"
LINK
chmod +x "$tmp/selected linker"
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
if [ -f "$tmp/foreign.c" ]; then shasum -a 256 "$tmp/foreign.c" >> "$tmp/frozen.sha256"; fi
shasum -a 256 "$compiler" "$tmp/query.meh" "$tmp/query-stdlib.meh" "$tmp/selected linker" "$tmp/reference/before.dylib" "$tmp/reference/after.dylib" "$tmp/reference/std-before.dylib" "$tmp/reference/std-after.dylib" >> "$tmp/frozen.sha256"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
export MEH_PROVIDER_ORIGINAL="$tmp/providers/libmeh_runtime.dylib" MEH_PROVIDER_SAVED="$tmp/providers/saved.dylib" MEH_PROVIDER_REPLACEMENT="$tmp/reference/after.dylib" MEH_PROVIDER_ARGUMENTS="$tmp/arguments" MEH_PROVIDER_COPY="$tmp/copy"
build_cached_provider_probe() {
 env -u DYLD_LIBRARY_PATH -u DYLD_FALLBACK_LIBRARY_PATH LD_LIBRARY_PATH="$tmp/providers" MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" \
  "$limit" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" $embed --linker /usr/bin/ld --strip never -o "$image" > "$tmp/cache.log" 2>&1 || { cat "$tmp/cache.log" >&2; exit 1; }
}
for kind in ${MEH_INSTALLED_INPUT_KINDS:-runtime stdlib}; do
 source="$tmp/query.meh"; embed=--static-stdlib
 export MEH_PROVIDER_ORIGINAL="$tmp/providers/libmeh_runtime.dylib" MEH_PROVIDER_REPLACEMENT="$tmp/reference/after.dylib"
 if [ "$kind" = stdlib ]; then
  source="$tmp/query-stdlib.meh"; embed=
  export MEH_PROVIDER_ORIGINAL="$tmp/providers/libmeh_std.dylib" MEH_PROVIDER_REPLACEMENT="$tmp/reference/std-after.dylib"
 fi
for backend in ${MEH_INSTALLED_INPUT_BACKENDS:-native llvm}; do
 selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
 install_provider "$tmp/reference/before.dylib" runtime
 if [ "$kind" = stdlib ]; then install_provider "$tmp/reference/std-before.dylib" std; fi
 rm -f "$MEH_PROVIDER_SAVED" "$tmp/arguments" "$tmp/copy"
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$kind-$backend" DYLD_LIBRARY_PATH="$tmp/providers" "$limit" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" $embed --linker "$tmp/selected linker" --strip never -o "$tmp/program-$kind-$backend" > "$tmp/$kind-$backend.log" 2>&1 || { cat "$tmp/$kind-$backend.log" >&2; exit 1; }
 [ -s "$tmp/copy" ] || { printf 'selected linker did not receive held runtime image\n' >&2; exit 1; }
 logical="$(CDPATH= cd -- "$tmp/providers" && pwd -P)/libmeh_$kind.dylib"
 if [ "$kind" = stdlib ]; then logical="$(CDPATH= cd -- "$tmp/providers" && pwd -P)/libmeh_std.dylib"; fi
 if grep -Fxq "$logical" "$tmp/arguments"; then printf 'selected linker also received an unfrozen provider operand\n' >&2; exit 1; fi
 private=$(cat "$tmp/copy")
 [ ! -e "$private" ] || { printf 'private provider input survived linking\n' >&2; exit 1; }
 cmp "$MEH_PROVIDER_ORIGINAL" "$MEH_PROVIDER_REPLACEMENT"
 mv "$MEH_PROVIDER_SAVED" "$MEH_PROVIDER_ORIGINAL"
 actual=0; DYLD_LIBRARY_PATH="$tmp/providers" "$limit" -k 2 10 "$tmp/program-$kind-$backend" || actual=$?
 [ "$actual" = 8 ] || { printf 'held runtime executable returned %s, expected 8\n' "$actual" >&2; exit 1; }
 # The mutation wrapper executes arbitrary commands and cannot attest its
 # linker inputs for reuse. Its held-input assertions are about that link.
 if [ -d "$tmp/cache-$kind-$backend" ]; then
  entry=$(find "$tmp/cache-$kind-$backend" -name "program-$kind-$backend.entry" -type f -print)
  [ -z "$entry" ] || { printf 'custom linker published an executable cache entry\n' >&2; exit 1; }
 fi
 if [ "${MEH_INSTALLED_INPUT_FOREIGN:-0}" = 1 ]; then
  printf 'Installed provider inputs: %s/%s foreign-source driver operands stayed frozen\n' "$kind" "$backend"
  continue
 fi
 # LD_LIBRARY_PATH selects the fixture providers without overriding dyld's
 # loader environment for the compiler and its attested linker process.
 cache="$tmp/reuse-cache-$kind-$backend"; image="$tmp/cached-$kind-$backend"
 build_cached_provider_probe
 entry=$(find "$cache" -name "cached-$kind-$backend.entry" -type f -print)
 [ -f "$entry" ] || { printf 'missing installed-provider executable cache entry\n' >&2; exit 1; }
 shasum -a 256 "$entry" > "$tmp/entry.sha256"
 stat -f '%i %m %c %z' "$entry" > "$tmp/entry.stat"
 build_cached_provider_probe
 grep -Fq "BUILD $image: up to date (cached)" "$tmp/cache.log" || { cat "$tmp/cache.log" >&2; exit 1; }
 shasum -a 256 -c "$tmp/entry.sha256" > "$tmp/entry-check.log"
 stat -f '%i %m %c %z' "$entry" > "$tmp/entry-after.stat"
 cmp "$tmp/entry.stat" "$tmp/entry-after.stat"
 actual=0; DYLD_LIBRARY_PATH="$tmp/providers" "$limit" -k 2 10 "$image" || actual=$?
 [ "$actual" = 8 ] || { printf 'cached provider executable returned %s, expected 8\n' "$actual" >&2; exit 1; }
 printf 'Installed provider inputs: %s/%s replacement during linking and warm reuse passed\n' "$kind" "$backend"
done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
