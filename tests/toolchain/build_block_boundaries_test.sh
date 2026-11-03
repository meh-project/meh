#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-build-block-boundaries.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Build-block boundary artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/cross" "$tmp/object" "$tmp/missing"
cat > "$tmp/cross/main.meh" <<'MEH'
@mod main
@build
{
	if build.OS() == "linux" and build.Arch() == "x86_64"
	{
		println("TARGET=correct")
	}
	else { println("wrong target metadata") }
}
unknownBuildBoundaryProbe()
MEH
cp "$root/tests/toolchain/build_values.meh" "$tmp/object/main.meh"
sed 's/build.GREETING()/build.MISSING()/' "$root/tests/toolchain/build_values.meh" > "$tmp/missing/main.meh"
find "$tmp/cross" "$tmp/object" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
for backend in native llvm; do
	selection=
	if [ "$backend" = llvm ]; then selection=llvm; fi
	# Stop deliberately at parent analysis: no Linux linker, runtime or target
	# execution is needed. Reaching its diagnostic proves the host block ran
	# and produced valid output using the final target's metadata.
	if MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/cross/main.meh" \
		--target linux/x86_64 --stdlib "$stdlib" --static-runtime --static-stdlib -o "$tmp/cross-program" > "$tmp/$backend.log" 2>&1; then
		echo 'Invalid parent programme was accepted' >&2; exit 1
	fi
	grep -q 'unknownBuildBoundaryProbe' "$tmp/$backend.log" || { cat "$tmp/$backend.log" >&2; exit 1; }
	if grep -q '@build block failed\|@build output must' "$tmp/$backend.log"; then cat "$tmp/$backend.log" >&2; exit 1; fi
	printf 'Host block with Linux/x86_64 metadata: %s passed\n' "$backend"
	# Ordinary builds must still reject keys absent from evaluated block output.
	if MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/missing/main.meh" \
		--stdlib "$stdlib" --static-runtime --static-stdlib -o "$tmp/missing-program" > "$tmp/$backend-missing.log" 2>&1; then
		echo 'Unknown build value was accepted' >&2; exit 1
	fi
	grep -q 'MISSING' "$tmp/$backend-missing.log" || { cat "$tmp/$backend-missing.log" >&2; exit 1; }
	if grep -q '@build block failed\|@build output must' "$tmp/$backend-missing.log"; then cat "$tmp/$backend-missing.log" >&2; exit 1; fi
	printf 'Unknown build value rejected: %s passed\n' "$backend"
done
MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/object/main.meh" \
	--stdlib "$stdlib" --linker mld -o "$tmp/program.o" > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
file "$tmp/program.o" | grep -q 'Mach-O 64-bit object arm64'
printf 'Host block executes while parent emits an object: passed\n'
for step in cold warm; do
	MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=0 MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/object/main.meh" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --linker mld -o "$tmp/program" > "$tmp/$step.log" 2>&1 || { cat "$tmp/$step.log" >&2; exit 1; }
	"$limit" -k 2 10 "$tmp/program" > "$tmp/stdout"
	printf 'hello\n' > "$tmp/expected.stdout"
	cmp "$tmp/expected.stdout" "$tmp/stdout"
done
grep -q 'up to date (cached)' "$tmp/warm.log" || { cat "$tmp/warm.log" >&2; exit 1; }
printf 'Host block leaves parent warm-cache reuse intact: passed\n'
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
