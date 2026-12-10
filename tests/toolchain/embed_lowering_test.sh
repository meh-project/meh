#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: embed_lowering_test.sh COMPILER FROZEN_STDLIB [SOURCE_ROOT] [CACHE_DIR]}
stdlib=${2:?usage: embed_lowering_test.sh COMPILER FROZEN_STDLIB [SOURCE_ROOT] [CACHE_DIR]}
source_root=${3:-"$root"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$source_root" in /*) ;; *) source_root="$PWD/$source_root" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-embed-lowering.XXXXXX")
cache=${4:-"$tmp/cache"}
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Embedded lowering artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit" "$tmp/data"
cp "$root/tests/toolchain/fixtures/embed_lowering/main.meh" "$tmp/unit/main.meh"
cp "$source_root/mehc/compiler/irgen_embed.meh" "$tmp/unit/irgen_embed.meh"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	if ! MEH_LEAK=0 MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" "$tmp/data" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	grep -Fxq 'ok embedded lowering (20 checks)' "$tmp/run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
	rm "$tmp/test"
	printf 'Embedded lowering: %s passed (20 checks, zero leaks)\n' "$backend"
done
