#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: cache_record_test.sh COMPILER [STDLIB] [SOURCE_ROOT]}
stdlib=${2:-"$root/stdlib"}
source_root=${3:-"$root"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$source_root" in /*) ;; *) source_root="$PWD/$source_root" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-cache-record.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Cache record artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir -p "$tmp/unit" "$tmp/fixture" "$tmp/library" "$tmp/shared" "$tmp/artifacts"
cp "$root/tests/toolchain/fixtures/cache_record/"*.meh "$tmp/unit/"
cp "$source_root/mehc/build_hash.meh" "$tmp/unit/build_hash.meh"
if [ -f "$source_root/mehc/build_digest_linux.meh" ]; then cp "$source_root/mehc/build_digest_linux.meh" "$tmp/unit/digest.meh"; fi
ruby - "$source_root" "$tmp/unit" <<'RUBY'
root, unit = ARGV
record = File.read(root + '/mehc/build_cache_record.meh').gsub(/\bos\.Rename\(/, 'auditRename(').gsub('nano()', 'auditNano()').gsub('os.Open(', 'auditRecordOpen(')
File.write(unit + '/record.meh', record)
image = root + '/mehc/targetimage/image.meh'
if File.file?(image)
	Dir.mkdir(unit + '/targetimage')
	File.write(unit + '/targetimage/image.meh', File.read(image))
	Dir.glob(unit + '/*.meh').each do |fixture|
		text = File.read(fixture)
		next unless text.include?('artifactMatchesTarget(')
		File.write(fixture, "@inc ./targetimage\n" + text.gsub('artifactMatchesTarget(', 'targetimage.ArtifactMatchesTarget('))
	end
end
sets = {

 'build_cache.meh' => %w[buildCacheRecordPath writeArtifactBytes writeArtifactFile writeArtifactTemporary cachedOutputMatches restoreCachedOutput restoreGuardedCachedOutput cachedArtifactMatchesTarget cacheArtifactByIdentity hasCacheKey publishOwnedBuildCache],
 'build_target_image.meh' => %w[objectMatchesTarget macosTargetVersion macosVersionEncoding relocatableObjectMatchesTarget elfLinkedImageMatchesKind artifactMatchesTarget linkedImageMatchesTarget],
 'build_output_paths.meh' => %w[libraryHeaderPath libraryHeaderConflicts],
 'build_tools.meh' => %w[isAppleHost isAppleTarget macosVersion dirOf stemName libraryNameFromOutput]
}
sets.each do |file, names|
 next if file == 'build_target_image.meh' && File.file?(image)
 path = root + '/mehc/' + file
 path = root + '/mehc/build_core.meh' if file == 'build_target_image.meh' && !File.file?(path)
 content = File.read(path)
 functions = names.map do |name|
  next if name == 'macosVersion' && File.file?(image)
  fn = content[/^fn #{name}\(.*?^\}/m] or abort "missing #{name}"
  fn = fn.gsub('os.Create(', 'auditCreate(') if name == 'writeArtifactBytes'
  fn = fn.gsub('os.CreateTemp(', 'auditCreateTemp(') if name == 'writeArtifactTemporary'
  fn = fn.gsub('os.Rename(', 'auditOutputRename(').gsub('os.Chmod(', 'auditOutputChmod(').gsub('nano()', 'auditNano()') if name == 'restoreGuardedCachedOutput'
  fn
 end
 File.write(unit + '/' + file, "@mod mehc\n@inc ar\n@inc object\n@inc io\n" + (File.file?(image) ? "@inc ./targetimage\n" : "") + functions.compact.join("\n") + "\n")
end
RUBY
ruby - "$source_root" "$tmp/unit" <<'RUBY_SIDECARS'
root, unit = ARGV
path = root + '/mehc/arm64_backend_object.meh'
path = root + '/mehc/arm64_backend.meh' unless File.file?(path)
source = File.read(path)
body = source[/^\tif o\.emitAsm and o\.cacheOutput != nil \{ o\.cacheOutput\.assembly = strbytes\(source\) \}\n\tif o\.emitAsm and [^\n]+\n\t\{\n.*?^\t\}/m] or abort 'missing native assembly publication'
text = "@mod mehc\nfn generalAssemblyPublication(source:string, outPath:string, o:BuildOptions) int64\n{\n#{body}\n\tret 0\n}\n"
source = File.read(root + '/mehc/arm64_native_objects.meh')
body = source[/^\t\tif o\.cacheOutput != nil \{ o\.cacheOutput\.assembly = strbytes\(assembly\) \}\n\t\tif [^\n]+could not retain assembly sidecar[^\n]+/] or abort 'missing scalar assembly publication'
text += "fn scalarAssemblyPublication(assembly:string, outPath:string, o:BuildOptions) int64\n{\n\tif o.emitAsm\n\t{\n#{body}\n\t}\n\tret 0\n}\n"
File.write(unit + '/native_publication.meh', text)
RUBY_SIDECARS
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
export MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND=
# Small real linked outputs exercise only the caller matrix, never the
# exhaustive truncation/corruption loops over the small synthetic record.
sdk=$(xcrun --sdk macosx --show-sdk-path)
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
# Independent assembler/linker controls avoid rebuilding the runtime for each
# format fixture. Compiler-produced output restoration has its own CLI test.
for value in 17 23; do
 printf '.text\n.globl _main\n_main:\n mov w0, #%s\n ret\n' "$value" > "$tmp/fixture/$value.s"
 /usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/fixture/$value.s" -o "$tmp/fixture/$value.o"
 /usr/bin/ld -arch arm64 -platform_version macos 15.0 "$sdk_version" -syslibroot "$sdk" -e _main "$tmp/fixture/$value.o" -lSystem -o "$tmp/artifacts/$value"
done
printf '.text\n.globl _cacheValue\n_cacheValue:\n mov w0, #17\n ret\n' > "$tmp/fixture/value.s"
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/fixture/value.s" -o "$tmp/fixture/value.o"
/usr/bin/ar -rcs "$tmp/artifacts/libcache_fixture.lib" "$tmp/fixture/value.o"
/usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 "$sdk_version" -syslibroot "$sdk" -install_name @rpath/libcache_shared.dylib "$tmp/fixture/value.o" -lSystem -o "$tmp/artifacts/libcache_shared.dylib"
printf 'long long cacheValue(void);\n' > "$tmp/artifacts/cache_fixture.h"
cp "$tmp/artifacts/cache_fixture.h" "$tmp/artifacts/cache_shared.h"
cp "$tmp/fixture/value.s" "$tmp/artifacts/libcache_fixture.lib.s"
for backend in ${MEH_CACHE_RECORD_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 mkdir -p "$tmp/data-$backend/key-stdlib/mehk"
 ruby -e 'File.open(ARGV.fetch(0), "wb") { |file| file.truncate(1_073_741_825) }' "$tmp/data-$backend/oversized-artifact"
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 180 "$tmp/test" "$tmp/data-$backend" "$tmp/artifacts/17" "$tmp/artifacts/23" "$tmp/artifacts/libcache_fixture.lib" "$tmp/artifacts/cache_fixture.h" "$tmp/artifacts/libcache_fixture.lib.s" "$tmp/artifacts/libcache_shared.dylib" "$tmp/artifacts/cache_shared.h" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 summary=$(grep -E '^ok cache record \([0-9]+ checks\)$' "$tmp/run.log")
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 rm "$tmp/test"
 printf 'Cache record: %s passed; %s; zero leaks\n' "$backend" "$summary"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
