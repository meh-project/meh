#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: extension_type_namespaces_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-extension-types.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Extension type artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/project"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_PROFILE_OUTPUT MEH_MEMORY_STATS MEH_CORO_STATS
for order in imported-first own-first; do
	if [ "$order" = imported-first ]; then
		printf '@inc syntax\n' > "$tmp/project/main.meh"
		cat "$root/tests/toolchain/fixtures/extension_type_namespaces/type.meh" >> "$tmp/project/main.meh"
	else
		cat "$root/tests/toolchain/fixtures/extension_type_namespaces/type.meh" > "$tmp/project/main.meh"
		printf '@inc syntax\n' >> "$tmp/project/main.meh"
	fi
	cat "$root/tests/toolchain/fixtures/extension_type_namespaces/body.meh" >> "$tmp/project/main.meh"
	"$limit" -k 2 30 "$compiler" check "$tmp/project/main.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || { cat "$tmp/check.log" >&2; exit 1; }
	for backend in ${MEH_EXTENSION_TYPE_BACKENDS:-native llvm}; do
		selection=; linker=--linker=mld
		if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/project/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
		if [ "$backend" = native ]; then ! grep -Fq 'generating LLVM IR' "$tmp/build.log"; fi
		MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
		[ ! -s "$tmp/stdout" ]
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr"
		rm "$tmp/check"
		printf 'extension type namespaces: %s %s passed\n' "$order" "$backend"
	done
done
