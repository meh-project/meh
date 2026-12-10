#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: tool_code_identity_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
work=$(mktemp -d "$temporary_root/meh-tool-signature.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Tool signature artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/unit" "$work/data"
cp "$root/mehc/tooling/toolchain/tool_code_identity.meh" "$work/unit/code.meh"
cp "$root/mehc/platform/host/build_digest_linux.meh" "$work/unit/digest.meh"
cp "$root/mehc/tooling/toolchain/tool_image_dependencies.meh" "$root/tests/toolchain/fixtures/tool_dependency_metadata.meh" "$work/unit/"
cp "$root/tests/toolchain/fixtures/tool_code_identity.meh" "$work/unit/main.meh"
{ printf '@mod mehc\n@inc os\n@inc io\n'; sed -n '/^const buildCacheRecordMaxLimit:/p; /^const buildCache.*Magic:/p; /^fn cacheRecordLine(/,/^}/p; /^fn cacheRecordHex(/,/^}/p; /^fn readExactBuildBytes(/,/^}/p; /^fn readBuildCacheBytes(/,/^}/p; /^fn readMatchingBuildBytes(/,/^}/p' "$root/mehc/build/cache/build_cache_record.meh"; } > "$work/unit/read.meh"
ruby "$root/tests/toolchain/fixtures/tool_code_identity.rb" "$work/data"
ruby "$root/tests/toolchain/fixtures/tool_dependency_metadata.rb" "$work/data"
linker=$(/usr/bin/xcrun --find ld)
index=0
for file in /usr/bin/touch "$linker" "$compiler"; do
	index=$((index + 1)); name="native image $index"
	cp "$file" "$work/data/$name"
	/usr/bin/codesign -d --verbose=4 "$file" > "$work/codesign-$index.log" 2>&1
	hash=$(sed -n 's/^CDHash=//p' "$work/codesign-$index.log")
	[ -n "$hash" ]
	printf '%s\tcontains\t%s\n' "$name" "$hash" >> "$work/data/cases.tsv"
done
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$work/unit"
find "$work/unit" "$work/data" "$stdlib" -type f -exec shasum -a 256 {} + > "$work/frozen.sha256"
shasum -a 256 "$compiler" >> "$work/frozen.sha256"
[ -n "$cache" ] || cache="$work/cache"
limit=$(command -v gtimeout || command -v timeout)
for backend in ${MEH_TOOL_SIGNATURE_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$work/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --strip never --force -o "$work/check" > "$work/$backend.build.log" 2>&1 || { cat "$work/$backend.build.log" >&2; exit 1; }
	MEH_LEAK=1 "$limit" -k 2 30 "$work/check" "$work/data" > "$work/$backend.run.log" 2>&1 || { cat "$work/$backend.run.log" >&2; exit 1; }
	grep -Eq '^ok tool code identities \([0-9]+ checks\)$' "$work/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/$backend.run.log"
	cat "$work/$backend.run.log"
	rm "$work/check"
done
shasum -a 256 -c "$work/frozen.sha256" > "$work/frozen.verify.log"
