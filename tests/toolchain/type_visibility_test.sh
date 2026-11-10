#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: type_visibility_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
temporary_root=${TMPDIR:-"$root/.bench-work"}; mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-type-visibility.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Type visibility artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/project"
cp -R "$root/tests/toolchain/fixtures/type_visibility/hidden" "$root/tests/toolchain/fixtures/type_visibility/visible" "$tmp/project/"
[ -n "$cache" ] || cache="$tmp/cache"
limit=$(command -v gtimeout || command -v timeout)
for kind in class enum interface; do
	body=body.meh
	if [ "$kind" = class ]; then cp "$root/tests/toolchain/fixtures/type_visibility/visible/main.meh" "$tmp/project/visible/main.meh"; else cp "$root/tests/toolchain/fixtures/type_visibility/$kind.meh" "$tmp/project/visible/main.meh"; body=${kind}_body.meh; fi
for order in hidden-first visible-first; do
	if [ "$order" = hidden-first ]; then printf '@inc ./hidden\n@inc ./visible\n' > "$tmp/project/main.meh"; else printf '@inc ./visible\n@inc ./hidden\n' > "$tmp/project/main.meh"; fi
	cat "$root/tests/toolchain/fixtures/type_visibility/$body" >> "$tmp/project/main.meh"
	"$limit" -k 2 30 "$compiler" check "$tmp/project/main.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || { cat "$tmp/check.log" >&2; exit 1; }
	for backend in ${MEH_TYPE_VISIBILITY_BACKENDS:-native llvm}; do
		selection=; linker=--linker=mld
		if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/project/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
		if [ "$backend" = native ]; then ! grep -Fq 'generating LLVM IR' "$tmp/build.log"; fi
		MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
		rm "$tmp/check"
		printf 'type visibility: %s %s %s passed\n' "$kind" "$order" "$backend"
	done
done
done
mkdir "$tmp/stored"
cp -R "$root/tests/toolchain/fixtures/stored_types/alpha" "$root/tests/toolchain/fixtures/stored_types/beta" "$root/tests/toolchain/fixtures/stored_types/consumer" "$tmp/stored/"
for order in alpha-first beta-first; do
	if [ "$order" = alpha-first ]; then printf '@inc ./alpha\n@inc ./beta\n' > "$tmp/stored/main.meh"; else printf '@inc ./beta\n@inc ./alpha\n' > "$tmp/stored/main.meh"; fi
	cat "$root/tests/toolchain/fixtures/stored_types/body.meh" >> "$tmp/stored/main.meh"
	"$limit" -k 2 30 "$compiler" check "$tmp/stored/main.meh" --stdlib "$stdlib" > "$tmp/stored-$order.check.log" 2>&1 || { cat "$tmp/stored-$order.check.log" >&2; exit 1; }
	for backend in ${MEH_TYPE_VISIBILITY_BACKENDS:-native llvm}; do
		selection=; linker=--linker=mld
		if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$tmp/stored/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/stored-check" > "$tmp/stored-$order-$backend.build.log" 2>&1 || { cat "$tmp/stored-$order-$backend.build.log" >&2; exit 1; }
		MEH_LEAK=1 "$limit" -k 2 15 "$tmp/stored-check" > "$tmp/stored-$order-$backend.run.log" 2>&1 || { cat "$tmp/stored-$order-$backend.run.log" >&2; exit 1; }
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stored-$order-$backend.run.log"
		printf 'stored types: %s %s passed\n' "$order" "$backend"
	done
done
cp "$root/tests/toolchain/fixtures/type_visibility/visible/main.meh" "$tmp/project/visible/main.meh"
reject() {
	message=$1; status=0
	"$limit" -k 2 30 "$compiler" check "${2:-$tmp/project/main.meh}" --stdlib "$stdlib" > "$tmp/reject.log" 2>&1 || status=$?
	[ "$status" = 1 ] && grep -Fq "$message" "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; exit 1; }
}
printf '@inc ./hidden\nfn main() { c = new Command(7) }\n' > "$tmp/project/main.meh"
reject "requires qualification: module 'hidden'"
printf '@inc ./hidden\n@inc ./visible\nfn main() { c = new Command(7) }\n' > "$tmp/project/main.meh"
reject "requires qualification"
printf '@inc ./alpha\n@inc ./beta\nfn main() { values:[]Token = alpha.Values() }\n' > "$tmp/stored/main.meh"
reject "requires qualification" "$tmp/stored/main.meh"
for invocation in 'beta.Sum(new alpha.Token(1))' 'sum = beta.Summer(); sum(new alpha.Token(1))'; do
	printf '@inc ./alpha\n@inc ./beta\nfn main() { %s }\n' "$invocation" > "$tmp/stored/main.meh"
	reject "requires struct beta.Token" "$tmp/stored/main.meh"
done
# Constructors must check source types before returning collection types.
printf '\nenum Key { Value }\n' >> "$tmp/project/hidden/main.meh"
for type in '[]Command' 'set[Key]' 'map[Key]int64' 'chan[Command]' 'map[string]Command' '[][]Command' '[]map[string]Command' 'map[string][]Command' 'chan[[]Command]' '[]fn(Command) Command'; do
	printf '@inc ./hidden\nfn main() { value = new(%s) }\n' "$type" > "$tmp/project/main.meh"
	reject "requires qualification: module 'hidden'"
	qualified=$(printf '%s' "$type" | sed -e 's/Command/hidden.Command/g' -e 's/Key/hidden.Key/g')
	printf '@inc ./hidden\nfn main() { value = new(%s) }\n' "$qualified" > "$tmp/project/main.meh"
	"$limit" -k 2 30 "$compiler" check "$tmp/project/main.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || { cat "$tmp/check.log" >&2; exit 1; }
done
