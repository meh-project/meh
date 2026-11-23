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

for target in darwin/arm64 darwin/amd64; do
	output="$work/assembly-${target##*/}"
	cp "$work/expected" "$output"
	mkdir "$output.s"
	if build -T "$target" --runtime none --emit-asm --force -o "$output"; then fail "$target accepted an assembly directory as a file"; fi
	cmp "$output" "$work/expected"
	rmdir "$output.s"
	build -T "$target" --runtime none --emit-asm --force -o "$output" || fail "$target emit-asm build failed"
	test -s "$output.s" || fail "$target did not publish assembly"
done

build --runtime none --debug-info -o "$work/debug" || fail 'first ARM64 debug build failed'
build --runtime none --debug-info -o "$work/debug" || fail 'ARM64 debug output was not recognised on rebuild'
test -d "$work/debug.dSYM" || fail 'debug companion is missing'

build --runtime none --static-runtime --static-stdlib -o "$work/cached" || fail 'native cache seed failed'
build --runtime none --static-runtime --static-stdlib -o "$work/cached" || fail 'native warm build failed'
grep -Fq 'up to date (cached)' "$work/build.log" || fail 'native image cache was not reused'

if build -T wasm32-unknown-wasi -o "$work/wasi"; then fail 'unsupported WASI build succeeded'; fi
grep -Fq 'IR-only emission remains available' "$work/build.log" || fail 'missing WASI build diagnostic'
"$compiler" emit-ir "$work/main.meh" --stdlib "$stdlib" -T wasm32-unknown-wasi -o "$work/wasi.ll" >"$work/ir.log" 2>&1 || fail 'WASI IR emission failed'
test -s "$work/wasi.ll" || fail 'WASI IR is empty'
printf '%s\n' 'Target selection, output ownership, sidecar publication and WASI IR passed'
