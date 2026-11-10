#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-allocation.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'allocation test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/mehc/arm64_machine.meh" "$root/mehc/arm64_code.meh" "$root/tests/toolchain/fixtures/arm64_machine_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_cfg_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_colour_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_rewrite_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_frames_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_allocation_unit.meh" "$tmp/unit/"
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-direct}
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
	MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/unit" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		-o "$tmp/$name" --force > "$tmp/$name.log" 2>&1 || { cat "$tmp/$name.log" >&2; exit 1; }
	"$timeout_bin" -k 5 20 "$tmp/$name"
done
