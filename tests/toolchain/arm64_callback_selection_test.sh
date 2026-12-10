#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
producer=${3:-$root/mehc}
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-arm64-callback-selection.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-0}" != 1 ]; then rm -rf "$tmp"; else printf 'Callback selection artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/arm64_callback_selection_unit.meh" \
	"$root/mehc/arm64/lowering/statements/arm64_generated_functions.meh" "$root/mehc/arm64/runtime/support/arm64_cleanup_callbacks_code.meh" \
	"$root/mehc/arm64/lowering/statements/arm64_code.meh" "$root/mehc/arm64/object/arm64_instruction_output.meh" \
	"$root/mehc/arm64/lowering/statements/arm64_control_code.meh" "$root/mehc/arm64/lowering/statements/arm64_raw_access_code.meh" \
	"$root/mehc/arm64/abi/arm64_stack_instructions.meh" "$tmp/unit/"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n@inc strings\n' > "$tmp/unit/selected.meh"
sed -n '/^fn arm64CollectionCallbacks(/,/^}/p; /^fn arm64CollectionCallback(/,/^}/p' "$root/mehc/arm64/lowering/collections/arm64_collection_lifetimes.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64ChannelCallbacks(/,/^}/p' "$root/mehc/arm64/runtime/tasks/arm64_channels.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64MapTupleSlotCallback(/,/^}/p' "$root/mehc/arm64/lowering/collections/arm64_map_tuples.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64ListBoxLinkCode(/,/^}/p' "$root/mehc/arm64/lowering/collections/arm64_list_store_code.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64CancellationSlotCallback(/,/^}/p' "$producer/arm64_cancellation.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64CRawCallOwner(/,/^}/p' "$producer/arm64_c_call_owners.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64RawValueCode(/,/^}/p; /^fn arm64RawMoveCode(/,/^}/p' "$root/mehc/arm64/lowering/statements/arm64_raw_scalar_code.meh" >> "$tmp/unit/selected.meh"
sed -n '/^fn arm64PlainCodeLabel/,$p' "$root/mehc/arm64/object/arm64_output_code.meh" >> "$tmp/unit/selected.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
for backend in '' llvm; do
	name=${backend:-direct}
	set -- --linker mld
	if [ "$backend" = llvm ]; then
		set --
		if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- --linker "$MEH_TEST_LLVM_LINKER"; fi
	fi
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 \
		"$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime \
		--static-stdlib --force "$@" -o "$tmp/$name" > "$tmp/$name.log" 2>&1; then
		cat "$tmp/$name.log" >&2; exit 1
	fi
	"$timeout_bin" -k 5 20 "$tmp/$name"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
