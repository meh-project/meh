#!/bin/sh
# Copy the real publisher into the cache unit with a minimal options type.
set -eu
root=$1
unit=$2
mode=$3
. "$(dirname -- "$0")/compiler_fixture_source.sh"
{
	printf '@inc binary\n'
	sed '/^fn legacyBuildOutputOwnerPath(/,/^}/d; /^fn buildOutputMayBeReplaced(/,/^}/d' "$(compiler_fixture_source "$root" build/publication/build_output_publication.meh)"
	sed -n '/^fn atomicModuleFile(/,/^}/p' "$(compiler_fixture_source "$root" build/modules/module_resolver.meh)" | sed 's/nano()/os.Pid()/'
	sed -n '/^fn moduleDigest(/,/^}/p' "$(compiler_fixture_source "$root" build/modules/module_dist.meh)"
	cat <<'MEH'
class BuildOptions
{
	buildOutputPath:string
	debugInfo:bool
	freestanding:bool
	trackOutputOwner:bool
	outputOwnerExpected:string
	force:bool
	replaceProviderCompanions:bool
	outputAssembly:[]byte
}
fn collectDebugPublication(_:string, _:string, _:[]PublicationFile, _:PublicationGuard) string { ret "unexpected debug bundle in cache fixture" }
fn cachedDarwinDebugImage(_:string, _:BuildCacheRecord, _:bool, _:bool, _:fn (string, string) error) bool { ret false }
fn forcedCacheOutput(path:string) BuildOptions
{
	o = new BuildOptions
	o.buildOutputPath = path
	o.force = true
	ret o
}
MEH
} >"$unit/output_publication.meh"
if [ "$mode" = faults ]; then
	sed -e 's/os.Chmod(staged, file.mode)/auditOutputChmod(staged, file.mode)/' \
		-e 's/os.Rename(guard.staged\[i\], file.path)/auditOutputRename(guard.staged[i], file.path)/' \
		"$(compiler_fixture_source "$root" build/modules/module_publication.meh)" >"$unit/module_publication.meh"
else
	cp "$(compiler_fixture_source "$root" build/modules/module_publication.meh)" "$unit/module_publication.meh"
fi
