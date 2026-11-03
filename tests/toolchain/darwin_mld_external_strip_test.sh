#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_mld_external_strip_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-mld-external-strip.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'External mld strip artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
env -u CC -u CXX -u MEH_BACKEND MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/mld" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
cat > "$tmp/pointers.s" <<'EOF'
.data
.p2align 3
.globl _pointers
.no_dead_strip _pointers
_pointers:
.rept 20000
.quad _main
.endr
.subsections_via_symbols
EOF
printf '@asm darwin/arm64 "%s/pointers.s"\nfn main() {}\n' "$tmp" > "$tmp/main.meh"
cat > "$tmp/selected-linker" <<'EOF'
#!/bin/sh
set -eu
output=
previous=
for operand; do
	if [ "$previous" = -o ]; then output=$operand; fi
	previous=$operand
done
"$MEH_TEST_MLD" "$@"
[ -n "$output" ] || exit 0
/usr/bin/strip "$output"
/usr/bin/codesign --force --sign - --timestamp=none --identifier meh_test "$output"
shasum -a 256 "$output" | awk '{print $1}' > "$MEH_TEST_LINK_HASH"
EOF
chmod +x "$tmp/selected-linker"
env -u CC -u CXX -u MEH_BACKEND MEH_TEST_MLD="$tmp/mld" MEH_TEST_LINK_HASH="$tmp/linked.sha256" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/main.meh" --stdlib "$root/stdlib" --runtime none --static-runtime --static-stdlib --strip always --linker "$tmp/selected-linker" -o "$tmp/program" > "$tmp/program.log" 2>&1 || { cat "$tmp/program.log" >&2; exit 1; }
shasum -a 256 "$tmp/program" | awk '{print $1}' > "$tmp/final.sha256"
cmp "$tmp/linked.sha256" "$tmp/final.sha256"
/usr/bin/codesign --verify --strict "$tmp/program"
/usr/bin/dyld_info -validate_only "$tmp/program"
"$tmp/program"
printf 'External mld preserves already stripped images and their fixups\n'
