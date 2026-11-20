#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: boundaries_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-pooka-boundaries.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'POOKA boundary artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$stdlib" "$tmp/stdlib"
cp "$root/stdlib/object/pooka/"*.meh "$tmp/stdlib/object/pooka/"
mkdir "$tmp/dispatch" "$tmp/unit"
cp "$root/tests/pooka/dispatch.meh" "$tmp/dispatch/main.meh"
printf '@mod mld\n' > "$tmp/dispatch/dispatch.meh"
sed -n '/^fn isDarwinCommand(/,/^}/p' "$root/tools/mld/main.meh" >> "$tmp/dispatch/dispatch.meh"
cp "$root/stdlib/object/pooka/"*.meh "$tmp/unit/"
cp "$root/tests/pooka/unit/main.meh" "$tmp/unit/main.meh"
export MEH_CACHE_DIR="$tmp/cache"
build()
{
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$1" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
}
run()
{
	if ! MEH_LEAK=1 "$timeout" -k 2 30 "$tmp/test" "$@" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -q '^meh leak report: 0 object(s) never freed (0 bytes total)$' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
}
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	build "$root/tests/pooka/verify.meh"
	run
	grep -Fq 'POOKA layouts, nested metadata, malformed input and ARM64 relocations pass' "$tmp/run.log"
	rm "$tmp/test"
	build "$tmp/unit"
	run
	rm "$tmp/test"
	build "$tmp/dispatch"
	run pooka
	run pooka -- -arch arm64
	for option in -o --output --entry --abi --format --build-id; do
		run pooka "$option" -arch input.pook
		run darwin "$option" value -arch arm64
	done
	for option in --output --entry --abi --format --build-id; do
		run pooka "$option=-arch" input.pook
		run darwin "$option=-arch" -arch arm64
	done
	run pooka -o-arch input.pook
	run darwin -o-arch -arch arm64
	run darwin -arch arm64
	run darwin -arch unsupported
	run darwin --entry -arch -arch arm64
	rm "$tmp/test"
	printf 'POOKA %s format, size, alignment and mld dispatch controls passed\n' "$backend"
done
