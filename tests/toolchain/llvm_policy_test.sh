#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mehc=${1:?pass a freshly built compiler}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-tool-policy.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache" TOOL_LOG="$tmp/tools"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/"* "$tmp/"
cp "$tmp/start.S" "$tmp/original.S"
cp "$tmp/kernel.ld" "$tmp/original.ld"
printf 'println("tool policy")\n' > "$tmp/wasi.meh"

fail() { echo "tool policy: $*" >&2; cat "$tmp/log" >&2; exit 1; }
for tool in cc ld selected; do
	cat > "$tmp/$tool" <<'TOOL'
#!/bin/sh
echo "${0##*/}" >> "$TOOL_LOG"
exit 97
TOOL
	chmod +x "$tmp/$tool"
done
export CC="$tmp/cc" LD="$tmp/ld" MEH_EXTERNAL_TOOLS=allow

build()
{
	"$mehc" build "$tmp/main.meh" --stdlib "$root/stdlib" --target none/amd64 \
		--freestanding --linker-script "$tmp/kernel.ld" -o "$tmp/kernel" --force "$@" >"$tmp/log" 2>&1
}

build || fail 'native build failed'
[ ! -e "$TOOL_LOG" ] || fail 'native build ran a fallback tool'
if build --cc "$tmp/selected"; then fail 'explicit compiler unexpectedly succeeded'; fi
[ "$(cat "$TOOL_LOG")" = selected ] || fail 'explicit compiler did not override CC'
rm "$TOOL_LOG"
printf '\n.incbin "payload"\n' >> "$tmp/start.S"
if build; then fail 'assembler fallback unexpectedly succeeded'; fi
grep -q 'built-in assembler failed' "$tmp/log" || fail 'assembler fallback was not diagnosed'
[ "$(cat "$TOOL_LOG")" = cc ] || fail 'assembler did not use CC'
rm "$TOOL_LOG"
mkdir "$tmp/bin"
ln -s ../cc "$tmp/bin/cc"
if (unset CC; PATH="$tmp/bin:$PATH" build); then fail 'default compiler unexpectedly succeeded'; fi
[ "$(cat "$TOOL_LOG")" = cc ] || fail 'assembler did not use cc when CC was unset'
rm "$TOOL_LOG"
if (MEH_EXTERNAL_TOOLS=deny build); then fail 'in-process assembler unexpectedly succeeded'; fi
[ ! -e "$TOOL_LOG" ] || fail 'in-process assembler ran CC'
cp "$tmp/original.S" "$tmp/start.S"

{ printf 'MEMORY { ram (rwx) : ORIGIN = 0x200000, LENGTH = 0x100000 }\n'; cat "$tmp/original.ld"; } > "$tmp/kernel.ld"
if build; then fail 'linker fallback unexpectedly succeeded'; fi
grep -q 'built-in linker failed' "$tmp/log" || fail 'linker fallback was not diagnosed'
[ "$(cat "$TOOL_LOG")" = ld ] || fail 'linker fallback did not use LD'
rm "$TOOL_LOG"
ln -s ../ld "$tmp/bin/ld"
if (unset LD; PATH="$tmp/bin:$PATH" build); then fail 'default linker unexpectedly succeeded'; fi
[ "$(cat "$TOOL_LOG")" = ld ] || fail 'linker fallback did not use ld when LD was unset'
rm "$TOOL_LOG"
if build --linker "$tmp/selected"; then fail 'explicit linker unexpectedly succeeded'; fi
[ "$(cat "$TOOL_LOG")" = selected ] || fail 'explicit linker did not override LD'
rm "$TOOL_LOG"
if build --linker mld; then fail 'in-process linker unexpectedly succeeded'; fi
if (MEH_EXTERNAL_TOOLS=deny build); then fail 'in-process linker unexpectedly succeeded'; fi
[ ! -e "$TOOL_LOG" ] || fail 'in-process linker ran LD'
if [ -n "${MEH_TEST_ELF_LINKER:-}" ]; then
	(LD="$MEH_TEST_ELF_LINKER" build) || fail 'external linker failed to finish the ELF'
	[ -s "$tmp/kernel.elf" ] || fail 'external linker did not publish an ELF'
fi

cp "$tmp/original.ld" "$tmp/kernel.ld"
for value in llvm arm64-elf amd64-native; do
	(MEH_BACKEND="$value" build) || fail 'obsolete backend variable changed the build'
done
[ ! -e "$TOOL_LOG" ] || fail 'obsolete backend variable selected an external tool'
if "$mehc" emit-ir "$tmp/wasi.meh" --stdlib "$root/stdlib" -o "$tmp/native.ll" >"$tmp/log" 2>&1; then
	fail 'native IR unexpectedly emitted'
fi
grep -q 'supports WASI targets only' "$tmp/log" || fail 'missing native IR diagnostic'
"$mehc" emit-ir "$tmp/wasi.meh" --stdlib "$root/stdlib" --target=wasm32-unknown-wasi \
	-o "$tmp/wasi.ll" >"$tmp/log" 2>&1 || fail 'WASI IR emission failed'
[ -s "$tmp/wasi.ll" ] && [ ! -e "$TOOL_LOG" ] || fail 'WASI IR emission ran a native tool or produced empty output'
echo 'native tool policy and WASI IR: ok'
