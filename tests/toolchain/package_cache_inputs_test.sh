#!/bin/sh
set -eu
compiler=${1:?usage: package_cache_inputs_test.sh COMPILER STDLIB [LIBRARY_DIR] (omit LIBRARY_DIR for helper checks)}
stdlib=${2:?usage: package_cache_inputs_test.sh COMPILER STDLIB [LIBRARY_DIR] (omit LIBRARY_DIR for helper checks)}
libraries=${3:-}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
if [ -n "$libraries" ]; then case "$libraries" in /*) ;; *) libraries="$PWD/$libraries" ;; esac; fi
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-package-inputs.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Package cache input artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'package cache inputs: %s\n' "$*" >&2; exit 1; }
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || fail 'compiler, standard library and timeout are required'
# With no shared-library directory, exercise the actual package cache helpers
# and record encoder against controlled files, without building a compiler.
if [ -z "$libraries" ]; then
	mkdir "$tmp/unit"
	cp "$root/tests/toolchain/fixtures/package_cache_records.meh" "$tmp/unit/main.meh"
	# Substitute only the final filesystem rename to model publication failure.
	sed 's/renameError = os.Rename(/renameError = proofRename(/' "$root/mehc/build/cache/build_cache_record.meh" > "$tmp/unit/record.meh"
	{ printf '@mod mehc\n@inc crypto\n'; sed -n '/^fn cacheDigestField(/,/^}/p; /^fn cacheDigestBytes(/,/^}/p; /^fn cacheDigestFinish(/,/^}/p' "$root/mehc/build/cache/build_hash.meh"; } > "$tmp/unit/hash.meh"
	cp "$root/mehc/platform/host/build_digest_linux.meh" "$tmp/unit/digest.meh"
	{ printf '@mod mehc\n@inc os\n@inc binary\n@inc io\n'; sed -n '/^fn packageCachePath(/,/^}/p; /^fn packageCacheHit(/,/^}/p; /^fn writePackageCache(/,/^}/p' "$root/mehc/build/publication/build_install.meh"; sed -n '/^fn writeArtifactBytes(/,/^}/p; /^fn writeArtifactFile(/,/^}/p; /^fn writeArtifactTemporary(/,/^}/p' "$root/mehc/build/cache/build_cache.meh"; } > "$tmp/unit/package.meh"
	# These record-only controls never acquire or launch a producer. Retain its
	# unused handle type; package_batch_test exercises the actual tool protocol.
	{ printf '@mod mehc\n@inc json\nclass BuildToolInput {}\n'; sed -n '/^class PackageStage$/,/^}/p; /^class PreparedPackage$/,/^}/p' "$root/mehc/build/publication/build_package.meh"; } > "$tmp/unit/prepared.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
	shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
	for backend in ${MEH_PACKAGE_CACHE_BACKENDS:-native llvm}; do
		selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
		mkdir "$tmp/data-$backend"
		if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="${MEH_PACKAGE_CACHE_DIR:-$tmp/cache}" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; fail "$backend helper build failed"; fi
		if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; fail 'native helper used LLVM'; fi
		if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" "$tmp/data-$backend" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; fail "$backend helper execution failed"; fi
		cat "$tmp/run.log"
		grep -Fxq 'ok package cache records (28 checks)' "$tmp/run.log" || fail 'missing helper assertions'
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log" || fail 'helper leaked'
		rm "$tmp/test"
		printf 'Package cache records: %s passed\n' "$backend"
	done
	shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
	exit 0
fi
[ -f "$libraries/libmeh_runtime_full.dylib" ] && [ -f "$libraries/libmeh_std_full.dylib" ] || fail 'an existing shared RT/Std pair is required'
mkdir "$tmp/project"
export DYLD_LIBRARY_PATH="$libraries" LIBRARY_PATH="$libraries" MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache"
archive="$tmp/result.tgz"
cat > "$tmp/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/cache/inputs")
	b = p.Binary("probe")
	b.Source("main.meh")
	p.Document("README.txt")
	mehk.AddProject(p)
}
MEH
printf 'fn main() int64 { ret 7 }\n' > "$tmp/project/main.meh"
printf 'first documentation\n' > "$tmp/project/README.txt"
package() {
	phase=$1
	if ! "$timeout" -k 5 90 "$compiler" package "$tmp/project" --stdlib "$stdlib" \
		--runtime full --debug-info --strip never --format tgz --output "$archive" --verbose > "$tmp/$phase.log" 2>&1; then
		cat "$tmp/$phase.log" >&2; fail "$phase packaging failed"
	fi
	[ -s "$archive" ] || fail "$phase archive is missing"
}
check_archive() {
	phase=$1; expected=$2
	mkdir "$tmp/extracted-$phase"
	tar -xzf "$archive" -C "$tmp/extracted-$phase"
	executable="$tmp/extracted-$phase/project/bin/probe"
	[ -x "$executable" ] || fail "$phase archive omitted the declared binary"
	cmp "$tmp/project/README.txt" "$tmp/extracted-$phase/project/share/inputs/docs/README.txt"
	status=0
	env -u DYLD_LIBRARY_PATH -u LIBRARY_PATH MEH_LEAK=0 MEHPROCS=1 \
		"$timeout" -k 5 30 "$executable" > "$tmp/$phase.stdout" 2> "$tmp/$phase.stderr" || status=$?
	if [ "$status" != "$expected" ]; then
		cat "$tmp/$phase.stdout" "$tmp/$phase.stderr" >&2
		fail "$phase archive returned $status instead of $expected"
	fi
	[ ! -s "$tmp/$phase.stdout" ] && [ ! -s "$tmp/$phase.stderr" ] || fail "$phase executable produced unexpected output"
}
package first
check_archive first 7
cp "$tmp/project/probe" "$tmp/first-built"
cp "$archive" "$tmp/first.tgz"
package repeat
check_archive repeat 7
if cmp -s "$tmp/first-built" "$tmp/project/probe"; then
	grep -Fq "PACKAGE: $archive (cached)" "$tmp/repeat.log" || fail 'identical built output did not reuse the package cache'
	cmp "$tmp/first.tgz" "$archive"
	printf 'Package cache inputs: identical built output reused the package cache\n'
else
	printf 'Package cache inputs: repeated child bytes differ; cache-hit assertion skipped\n'
fi
printf 'fn main() int64 { ret 8 }\n' > "$tmp/project/main.meh"
package source-change
# Packaging first rebuilds the child: prove that rebuilding succeeded even if
# the archive cache incorrectly selects the previous executable afterwards.
status=0
MEH_LEAK=0 "$timeout" -k 5 30 "$tmp/project/probe" > "$tmp/rebuilt.stdout" 2> "$tmp/rebuilt.stderr" || status=$?
[ "$status" = 8 ] || fail 'source change did not rebuild the child binary'
check_archive source-change 8
if grep -Fq "PACKAGE: $archive (cached)" "$tmp/source-change.log"; then fail 'changed compiled output reused a stale package cache'; fi
printf 'updated documentation\n' > "$tmp/project/README.txt"
package document-change
check_archive document-change 8
if grep -Fq "PACKAGE: $archive (cached)" "$tmp/document-change.log"; then fail 'changed documentation reused a stale package cache'; fi
printf 'Package cache inputs: rebuilt executable contents and documentation invalidation passed\n'
