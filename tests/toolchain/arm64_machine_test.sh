#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-machine.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'machine test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/mehc/arm64/machine/arm64_machine.meh" "$root/mehc/arm64/lowering/statements/arm64_code.meh" "$root/tests/toolchain/fixtures/arm64_machine_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_cfg_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_colour_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_rewrite_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_frames_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_unit.meh" "$tmp/unit/"
timeout_bin=$(command -v gtimeout || command -v timeout)
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
if ! MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/unit" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
	-o "$tmp/machine" --force > "$tmp/machine.build.log" 2>&1; then
	cat "$tmp/machine.build.log" >&2
	exit 1
fi
"$timeout_bin" -k 5 20 "$tmp/machine"
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64)
		# Scalar forwarding must preserve the SIMD load's upper-lane clearing.
		cat > "$tmp/simd.c" <<'EOF'
#include <stdint.h>
int main(void)
{
	uint64_t lanes[2];
	__asm__ volatile("movi v0.16b, #0xff\n\tfmov d0, d0\n\tstr q0, [%0]"
		: : "r"(lanes) : "v0", "memory");
	return lanes[0] != UINT64_MAX || lanes[1] != 0;
}
EOF
		xcrun cc "$tmp/simd.c" -o "$tmp/simd"
		"$tmp/simd"
		;;
esac
