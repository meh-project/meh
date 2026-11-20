#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}; source_root=${3:-"$root"}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-cache-kinds.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Cache kind artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data" "$tmp/output"
cp "$root/tests/toolchain/fixtures/cache_artifact_kinds/main.meh" "$tmp/unit/main.meh"
cp "$source_root/mehc/build_hash.meh" "$source_root/mehc/build_cache_record.meh" "$tmp/unit/"
if [ -f "$source_root/mehc/build_digest_linux.meh" ]; then cp "$source_root/mehc/build_digest_linux.meh" "$tmp/unit/digest.meh"; fi
ruby - "$source_root" "$tmp/unit" <<'RUBY'
source, unit = ARGV
image = source + '/mehc/targetimage/image.meh'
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

 'build_library_publication' => %w[populateArchive],
 'build_target_image' => %w[objectMatchesTarget macosTargetVersion macosVersionEncoding artifactMatchesTarget linkedImageMatchesTarget relocatableObjectMatchesTarget elfLinkedImageMatchesKind],
 'build_cache' => %w[buildCacheRecordPath writeArtifactFile writeArtifactTemporary writeArtifactBytes cachedOutputMatches restoreCachedOutput restoreGuardedCachedOutput cachedArtifactMatchesTarget cacheArtifactByIdentity publishOwnedBuildCache],
 'build_tools' => %w[isAppleHost isAppleTarget macosVersion dirOf stemName libraryNameFromOutput],
 'build_output_paths' => %w[libraryHeaderPath libraryHeaderConflicts]
}
sets.each do |file, names|
	next if file == 'build_target_image' && File.file?(image)
	path = source+'/mehc/'+file+'.meh'
	path = source+'/mehc/build_core.meh' if %w[build_library_publication build_target_image].include?(file) && !File.file?(path)
	text = File.read(path)
	functions = names.map do |name|
		next if name == 'macosVersion' && File.file?(image)
		body = text[/^fn #{name}\(.*?^\}/m]
		abort "missing #{name}" unless body || %w[relocatableObjectMatchesTarget elfLinkedImageMatchesKind].include?(name)
		body
	end.compact
	File.write(unit+'/'+file+'.meh', "@mod mehc\n@inc os\n@inc ar\n@inc object\n@inc io\n@inc binary\n"+(File.file?(image) ? "@inc ./targetimage\n" : "")+functions.join("\n")+"\n")
end
RUBY
llc=$(command -v llc); ld_lld=$(command -v ld.lld); lld_link=$(command -v lld-link); readobj=$(command -v llvm-readobj)
cat > "$tmp/value.ll" <<'IR'
define i64 @Value() { ret i64 17 }
IR
"$llc" -mtriple=x86_64-unknown-linux-gnu -relocation-model=pic -filetype=obj "$tmp/value.ll" -o "$tmp/data/elf-object"
"$ld_lld" --entry=Value "$tmp/data/elf-object" -o "$tmp/data/elf-exe"
"$ld_lld" -shared "$tmp/data/elf-object" -o "$tmp/data/elf-shared"
"$ld_lld" -pie --entry=Value --dynamic-linker=/lib64/ld-linux-x86-64.so.2 "$tmp/data/elf-object" -o "$tmp/data/elf-pie"
"$ld_lld" -pie --entry=Value --no-dynamic-linker "$tmp/data/elf-object" -o "$tmp/data/elf-static-pie"
"$llc" -mtriple=arm-unknown-linux-gnueabihf -filetype=obj "$tmp/value.ll" -o "$tmp/data/elf32-object"
"$ld_lld" --entry=Value "$tmp/data/elf32-object" -o "$tmp/data/elf32-exe"
"$ld_lld" -shared "$tmp/data/elf32-object" -o "$tmp/data/elf32-shared"
"$ld_lld" -pie --entry=Value --dynamic-linker=/lib/ld-linux-armhf.so.3 "$tmp/data/elf32-object" -o "$tmp/data/elf32-pie"
"$ld_lld" -pie --entry=Value --no-dynamic-linker "$tmp/data/elf32-object" -o "$tmp/data/elf32-static-pie"
"$llc" -mtriple=x86_64-pc-windows-msvc -filetype=obj "$tmp/value.ll" -o "$tmp/data/pe-object"
"$lld_link" /dll /noentry /export:Value "/out:$tmp/data/pe-shared" "$tmp/data/pe-object"
"$lld_link" /entry:Value /subsystem:console /nodefaultlib "/out:$tmp/data/pe-exe" "$tmp/data/pe-object"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
printf '.text\n.globl _Value\n_Value: mov x0, #17\n ret\n' > "$tmp/value.s"
/usr/bin/as -arch arm64 -mmacosx-version-min=15.0 "$tmp/value.s" -o "$tmp/data/macho-object"
/usr/bin/ld -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -e _Value "$tmp/data/macho-object" -o "$tmp/data/macho-exe"
/usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem "$tmp/data/macho-object" -o "$tmp/data/macho-shared"
for file in "$tmp/data/"*; do "$readobj" --file-headers --program-headers --dynamic-table "$file" > "$file.reference.log"; done
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
find "$tmp/unit" "$tmp/data" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" "$tmp/value.ll" "$tmp/value.s" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
for backend in ${MEH_CACHE_KIND_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker -o "$tmp/test" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
	MEH_LEAK=1 "$limit" -k 2 30 "$tmp/test" "$tmp/output" "$tmp/data" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
	cat "$tmp/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
