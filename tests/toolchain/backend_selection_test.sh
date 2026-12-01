#!/bin/bash
set -euo pipefail
unset MEH_BACKEND_OBJECT_ONLY
compiler=${1:?usage: backend_selection_test.sh COMPILER STDLIB}
stdlib=${2:?usage: backend_selection_test.sh COMPILER STDLIB}
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-backend-selection.XXXXXX")
trap 'rc=$?; if (( rc == 0 )); then rm -rf "$work"; else echo "preserving backend selection artefacts: $work" >&2; fi' EXIT
export MEH_CACHE_DIR="$work/cache" MEH_TRACE_PHASES=1 MEH_EXTERNAL_TOOLS=deny

printf 'fn main() int64 { ret 7 }\n' > "$work/main.meh"
printf 'unrelated file\n' > "$work/expected"
fail() { cat "$work"/*.log >&2; echo "error: $*" >&2; exit 1; }
build() { "$compiler" build "$work/main.meh" --stdlib "$stdlib" "$@" >"$work/build.log" 2>&1; }

for target in darwin/arm64 darwin/amd64 linux/arm64 linux/amd64; do
	output="$work/${target/\//-}"
	cp "$work/expected" "$output"
	if build -T "$target" --runtime none -o "$output"; then fail "$target overwrote an unrelated output"; fi
	grep -Fq 'already exists' "$work/build.log" || fail "missing $target overwrite diagnostic"
	cmp "$output" "$work/expected"
	build -T "$target" --runtime none --force -o "$output" || fail "forced $target build failed"
	build -T "$target" --runtime none -o "$output" || fail "$target could not replace its own output"
	cp "$work/expected" "$output"
	if build -T "$target" --runtime none -o "$output"; then fail "$target accepted a foreign replacement as its own"; fi
	cmp "$output" "$work/expected"
done

build --runtime none -o "$work/legacy" || fail 'legacy migration seed failed'
legacy_path=$(cd "$work" && pwd -P)/legacy
legacy_key=$(printf '%s' "$legacy_path" | shasum -a 256 | awk '{ print $1 }')
mkdir -p "$MEH_CACHE_DIR/output-owners"
printf '%s' "$(shasum -a 256 "$work/legacy" | awk '{ print $1 }')" > "$MEH_CACHE_DIR/output-owners/$legacy_key"
test ! -e "$work/.legacy.meh-owner" || fail 'unexpected sidecar ownership file next to output'
build --runtime none -o "$work/legacy" || fail 'legacy cache ownership was not recognised'
grep -q '^MEHOWNER1$' "$MEH_CACHE_DIR/output-owners/$legacy_key" || fail 'legacy ownership was not upgraded'
test ! -e "$work/.legacy.meh-owner" || fail 'unexpected sidecar ownership file after rebuild'

for target in darwin/arm64 darwin/amd64; do
	output="$work/assembly-${target##*/}"
	cp "$work/expected" "$output"
	mkdir "$output.s"
	if build -T "$target" --runtime none --emit-asm --force -o "$output"; then fail "$target accepted an assembly directory as a file"; fi
	cmp "$output" "$work/expected"
	rmdir "$output.s"
	build -T "$target" --runtime none --emit-asm --force -o "$output" || fail "$target emit-asm build failed"
	test -s "$output.s" || fail "$target did not publish assembly"
	cp "$output.s" "$work/previous-assembly"
	printf 'fn main() int64 { ret 8 }\n' > "$work/main.meh"
	build -T "$target" --runtime none --emit-asm -o "$output" || fail "$target could not rebuild its own sidecar"
	if cmp -s "$output.s" "$work/previous-assembly"; then fail "$target did not refresh its own sidecar"; fi
	printf 'fn main() int64 { ret 7 }\n' > "$work/main.meh"
	cp "$work/expected" "$output.s"
	cp "$output" "$work/previous-image"
	if build -T "$target" --runtime none --emit-asm -o "$output"; then fail "$target overwrote an unrelated sidecar"; fi
	grep -Fq 'already exists' "$work/build.log" || fail 'missing assembly overwrite diagnostic'
	cmp "$output.s" "$work/expected"
	cmp "$output" "$work/previous-image"
done

mkdir -p "$work/foreign.dSYM/Contents"
cp "$work/expected" "$work/foreign.dSYM/Contents/Info.plist"
if build --runtime none --debug-info -o "$work/foreign"; then fail 'debug build overwrote an unrelated bundle member'; fi
grep -Fq 'already exists' "$work/build.log" || fail 'missing debug overwrite diagnostic'
cmp "$work/expected" "$work/foreign.dSYM/Contents/Info.plist"
test ! -e "$work/foreign" && test ! -e "$work/foreign.dSYM/Contents/Resources" || fail 'failed debug build left new outputs'

build --runtime none --debug-info -o "$work/debug" || fail 'first ARM64 debug build failed'
build --runtime none --debug-info -o "$work/debug" || fail 'ARM64 debug output was not recognised on rebuild'
test -d "$work/debug.dSYM" || fail 'debug companion is missing'

build --runtime none --static-runtime --static-stdlib -o "$work/cached" || fail 'native cache seed failed'
build --runtime none --static-runtime --static-stdlib -o "$work/cached" || fail 'native warm build failed'
grep -Fq 'up to date (cached)' "$work/build.log" || fail 'native image cache was not reused'

for marker in build debug; do
	for output in "$work/debug" "$work/cached"; do
		mkdir "$output.$marker.pending"
		cp "$work/expected" "$output.$marker.pending/READY"
		flags=(--static-runtime --static-stdlib)
		if [[ $output == "$work/debug" ]]; then flags=(--debug-info); fi
		if build --runtime none "${flags[@]}" -o "$output"; then fail "build bypassed a retained $marker journal"; fi
		grep -Fq 'publication in progress or interrupted' "$work/build.log" || fail 'missing retained journal diagnostic'
		cmp "$work/expected" "$output.$marker.pending/READY"
		rm -r "$output.$marker.pending"
	done
done

cp "$work/expected" "$work/unavailable-cache"
for generation in 7 8; do
	printf 'fn main() int64 { ret %s }\n' "$generation" > "$work/main.meh"
	MEH_CACHE_DIR="$work/unavailable-cache" build -T linux/amd64 --runtime none -o "$work/offline" || fail 'cannot publish a single-file build without the cache'
done
cp "$work/expected" "$work/offline"
if MEH_CACHE_DIR="$work/unavailable-cache" build -T linux/amd64 --runtime none -o "$work/offline"; then fail 'cache-free build accepted a foreign replacement'; fi
cmp "$work/expected" "$work/offline"

if build -T wasm32-unknown-wasi -o "$work/wasi"; then fail 'unsupported WASI build succeeded'; fi
grep -Fq 'IR-only emission remains available' "$work/build.log" || fail 'missing WASI build diagnostic'
"$compiler" emit-ir "$work/main.meh" --stdlib "$stdlib" -T wasm32-unknown-wasi -o "$work/wasi.ll" >"$work/ir.log" 2>&1 || fail 'WASI IR emission failed'
test -s "$work/wasi.ll" || fail 'WASI IR is empty'
printf '%s\n' 'Target selection, output ownership, sidecar publication and WASI IR passed'
