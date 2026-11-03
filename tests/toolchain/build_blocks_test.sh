#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-build-blocks.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Build-block artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)
cat > "$tmp/main.meh" <<'MEH'
@mod main
@inc os
@build
{
	value, _ = os.Getenv("MEH_BUILD_BLOCK_VALUE")
	if len(build.Time()) == 0 { println("missing build time") }
	if value == "bad" { println("invalid build output") }
	println("VALUE=" + value)
}
println(build.VALUE())
MEH
shasum -a 256 "$compiler" "$tmp/main.meh" > "$tmp/frozen.sha256"
for backend in native llvm; do
	selection=
	set -- --linker mld
	if [ "$backend" = llvm ]; then
		selection=llvm
		set --
		if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- --linker "$MEH_TEST_LLVM_LINKER"; fi
	fi
	for step in first changed warm; do
		value=alpha
		if [ "$step" != first ]; then value=beta; fi
		log="$tmp/$backend-$step.log"
		if ! MEH_BACKEND="$selection" MEH_BUILD_BLOCK_VALUE="$value" MEH_CACHE_DIR="$tmp/cache" \
			"$limit" -k 5 120 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" \
			--static-runtime --static-stdlib --verbose --force "$@" -o "$tmp/$backend" > "$log" 2>&1; then
			cat "$log" >&2; exit 1
		fi
		"$limit" -k 2 10 "$tmp/$backend" > "$tmp/actual"
		printf '%s\n' "$value" > "$tmp/expected"
		cmp "$tmp/expected" "$tmp/actual"
		if [ "$backend" = native ] && rg -q 'optimising LLVM IR|/opt |/llc |/llvm-mc |/usr/bin/ld ' "$log"; then
			cat "$log" >&2; exit 1
		fi
	done
	if MEH_BACKEND="$selection" MEH_BUILD_BLOCK_VALUE=bad MEH_CACHE_DIR="$tmp/cache" \
		"$limit" -k 5 120 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib "$@" -o "$tmp/$backend" > "$tmp/$backend-invalid.log" 2>&1; then
		echo 'Invalid build output was accepted' >&2; exit 1
	fi
	rg -q '@build output must contain KEY=VALUE lines' "$tmp/$backend-invalid.log"
	"$limit" -k 2 10 "$tmp/$backend" > "$tmp/actual"
	cmp "$tmp/expected" "$tmp/actual"
	printf 'Host build blocks: %s environment changes and invalid output passed\n' "$backend"
done
# The OS import above includes foreign assembly, which deliberately disables
# reuse. Exercise cache hits separately with a pure Meh build block.
mkdir "$tmp/pure"
cp "$root/tests/toolchain/build_values.meh" "$tmp/pure/main.meh"
for step in cold warm; do
	MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 "$compiler" build "$tmp/pure/main.meh" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --linker mld -o "$tmp/pure-program" > "$tmp/pure-$step.log" 2>&1 || { cat "$tmp/pure-$step.log" >&2; exit 1; }
	"$limit" -k 2 10 "$tmp/pure-program" > "$tmp/actual"
	printf 'hello\n' > "$tmp/expected"
	cmp "$tmp/expected" "$tmp/actual"
done
rg -q 'up to date \(cached\)' "$tmp/pure-warm.log" || { cat "$tmp/pure-warm.log" >&2; exit 1; }
printf 'Host build blocks: pure Meh warm cache passed\n'
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
