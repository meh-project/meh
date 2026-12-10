#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mld_driver_compat_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?provide a full physically frozen stdlib containing the driver repairs}
cache=${3:-}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-mld-driver.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'MLD driver artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/unit/targetimage"
cp "$root/mehc/targetimage/image.meh" "$tmp/unit/targetimage/"
cp "$root/tests/object/fixtures/mld_driver_compat/"*.meh "$tmp/unit/"
extract() {
	awk -v name="$2" '$0 ~ ("^fn " name "\\(") { copying = 1 } copying { print } copying && $0 == "}" { exit }' "$1"
}
# Preserve complete current production function bodies; replace dependencies only.
{
	printf '@mod driverproof\n@inc strings\n@inc os\n@inc darwinlink\n@inc ./targetimage\n'
	sed -n '/^class LinkDirective$/,/^}/p' "$root/mehc/compiler/a_types.meh"
	sed -n '/^class AssemblyDirective$/,/^}/p' "$root/mehc/compiler/a_types.meh"
	extract "$root/mehc/build/driver/build_tools.meh" isAppleTarget
	extract "$root/mehc/build/driver/build_tools.meh" targetOsName
	extract "$root/mehc/build/driver/build_tools.meh" omitLocalSymbols
	extract "$root/mehc/build/driver/build_tools.meh" buildLinkFlags
	extract "$root/mehc/build/driver/build_tools.meh" listContains
	extract "$root/mehc/build/driver/build_tools.meh" dirOf
	extract "$root/mehc/build/driver/build_tools.meh" canonicalPath
	extract "$root/mehc/platform/link/executable_library_paths.meh" executableLibraryPaths
	extract "$root/mehc/build/driver/build_tools.meh" defaultMacosVersion
	extract "$root/mehc/tooling/toolchain/native_tools.meh" markNativeCompilers
	extract "$root/mehc/build/driver/build_native_inputs.meh" hasObjectiveCSource
	extract "$root/mehc/arm64/object/arm64_link_arguments.meh" arm64ExecutableLinkArguments
	extract "$root/mehc/platform/link/shared_link_arguments.meh" sharedLibraryLinkArguments
	extract "$root/mehc/platform/link/darwin_link_description.meh" darwinLinkDependencies
	extract "$root/mehc/platform/link/darwin_link_description.meh" darwinLinkArguments
	extract "$root/mehc/platform/link/darwin_internal_link.meh" darwinDriverLinkFlags
	extract "$root/mehc/platform/link/darwin_internal_link.meh" emitStrippedDarwinImage
	extract "$root/mehc/build/driver/build_tools.meh" commandResult
	extract "$root/mehc/build/driver/build_tools.meh" reportSuccessfulLinkWarnings
	extract "$root/mehc/build/driver/build_tools.meh" runLinkCmd | sed -e 's/os\.RunProgress(/proofRunProgress(/g' -e 's/os.Run(/proofRun(/g' -e 's/os.Isatty(/proofIsatty(/g'
	extract "$root/mehc/platform/link/darwin_internal_link.meh" runSelectedDarwinLink | sed -e 's/runCmd(/proofRunCmd(/g' -e 's/macholink\.DarwinCommandWithInputs(/proofDarwinCommandWithInputs(/g' -e 's/os.Writefile(/proofWritefile(/g' -e 's/os.Chmod(/proofChmod(/g' -e 's/os.Remove(/proofRemove(/g'
} > "$tmp/unit/production.meh"
grep -q '^fn runLinkCmd(' "$tmp/unit/production.meh"
grep -q '^fn runSelectedDarwinLink(' "$tmp/unit/production.meh"
[ -n "$cache" ] || cache="$tmp/cache"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
export MEH_CACHE_DIR="$cache"
unset MEH_LEAK
limit=$(command -v gtimeout || command -v timeout || true)
[ -n "$limit" ] || { echo 'timeout command required' >&2; exit 1; }
for backend in ${MEH_MLD_DRIVER_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$limit" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	files="$tmp/files-$backend"
	mkdir "$files"
	MEH_LEAK=1 "$limit" -k 2 30 "$tmp/check" "$files" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
	cat "$tmp/$backend.run.log"
	grep -q '^ok mld driver compatibility (200 checks)$' "$tmp/$backend.run.log"
	grep -q '^meh leak report: 0 object(s) never freed (0 bytes total)$' "$tmp/$backend.run.log"
	rm "$tmp/check"
done
# Independent Apple diagnostics use the actual Meh-generated object, no C helper.
if [ "$(uname -s)" = Darwin ]; then
	for pair in '__Z3foov|foo()' '__Z3addii|add(int, int)' '__ZN4demo3runEi|demo::run(int)' '__ZNK4demo5Thing3getEv|demo::Thing::get() const' '__Z3fooPKc|foo(char const*)' '__Z3fooRKi|foo(int const&)' '__ZN4demo5ThingC1Ev|demo::Thing::Thing()' '__ZN4demo5ThingD1Ev|demo::Thing::~Thing()' '__ZN4demo5ThingplEi|demo::Thing::operator+(int)' '__ZN4demo5ThingixEi|demo::Thing::operator[](int)' '__ZN4demo5ThingcviEv|demo::Thing::operator int()' '__Z999xv|__Z999xv'; do
		symbol=${pair%%|*}; expected=${pair#*|}
		status=0
		/usr/bin/ld -arch arm64 -platform_version macos 13.0 15.0 -dylib -demangle -u "$symbol" "$files/input.o" -o "$tmp/unused.dylib" > "$tmp/$symbol.reference.log" 2>&1 || status=$?
		[ "$status" = 1 ] || { cat "$tmp/$symbol.reference.log" >&2; exit 1; }
		grep -Fq -- "\"$expected\"" "$tmp/$symbol.reference.log"
	done
fi
