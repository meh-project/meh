#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: remove_tree_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR] [RECEIPT_DIR]}
stdlib=${2:?frozen stdlib required}
cache=${3:-}
receipts=${4:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-remove-tree.XXXXXX")
cleanup()
{
	status=$?
	if [ -n "$receipts" ]; then
		mkdir -p "$receipts"
		for file in "$tmp"/*.log "$tmp"/*.sha256; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done
	fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Cleanup test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/remove_tree/main.meh" "$tmp/unit/main.meh"
{
	printf '@mod cleanupcheck\n@inc os\n@inc strings\n'
	sed -n '/^fn removeTree(/,/^fn cmdTool(/p' "$root/mehc/build/driver/build_commands.meh" | sed '$d' |
		sed -e 's/os.Lstat(/cleanupLstat(/g' -e 's/os.Readdir(/cleanupReaddir(/g' -e 's/os.Remove(/cleanupRemove(/g' -e 's/os.RemoveDir(/cleanupRemoveDir(/g'
} > "$tmp/unit/actual.meh"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout || true)
[ -n "$limit" ] || { echo 'timeout command required' >&2; exit 1; }
unset MEH_LEAK
for backend in ${MEH_REMOVE_TREE_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --strip never $linker -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	mkdir "$tmp/files-$backend"
	MEH_LEAK=1 "$limit" -k 2 20 "$tmp/check" "$tmp/files-$backend" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
	cat "$tmp/$backend.run.log"
	grep -Fxq 'ok remove tree (91 checks)' "$tmp/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
	printf 'owned sentinel\n' > "$tmp/expected"
	cmp "$tmp/expected" "$tmp/files-$backend/outside/keep"
	shasum -a 256 "$tmp/files-$backend/outside/keep" > "$tmp/$backend.after.sha256"
	rm "$tmp/check"
done
