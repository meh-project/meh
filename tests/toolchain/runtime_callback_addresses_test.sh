#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler required}
stdlib=${2:-$root/stdlib}
host="$(uname -s):$(uname -m)"
case "$host" in
	Darwin:arm64) backends='native llvm' ;;
	Linux:x86_64) backends=llvm ;;
	*) exit 0 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime-callbacks.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Runtime callback artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
mkdir "$work/source"
cat > "$work/source/main.meh" <<'MEH'
extern fn meh_runtime_callback_address(index:uint64) uint64
fn main()
{
	for index = 0; index < 6; index += 1
	{
		if meh_runtime_callback_address(uint(index)) == uint(0) { exit(1) }
	}
	for index = [uint(6), uint(7), uint(0xffffffffffffffff)]
	{
		if meh_runtime_callback_address(index) != uint(0) { exit(2) }
	}
	println("runtime callback addresses and bounds passed")
}
MEH
for backend in ${MEH_CALLBACK_BACKENDS:-$backends}; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/source" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force -o "$work/check" > "$work/$backend.build.log" 2>&1 || { cat "$work/$backend.build.log" >&2; exit 1; }
	"$work/check"
	if [ "$host" = Darwin:arm64 ]; then /usr/bin/codesign --verify --strict "$work/check"; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$compiler" build \
		"$root/tests/toolchain/fixtures/arm64_scalar_callback" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib -Obalanced --force -o "$work/scalar" \
		> "$work/$backend.scalar.build.log" 2>&1 || { cat "$work/$backend.scalar.build.log" >&2; exit 1; }
	for workers in 1 4; do
		for arena in 1:1536 0:1536 1:512; do
			MEHPROCS=$workers MEH_ARENA=${arena%:*} MEH_ARENA_SIZE=${arena#*:} MEH_LEAK=1 \
				perl -e 'alarm 45; exec @ARGV' "$work/scalar" > "$work/scalar.out" 2> "$work/scalar.err" || {
				cat "$work/scalar.out" "$work/scalar.err" >&2; exit 1;
			}
			printf 'scalar callback homes passed\n' | cmp - "$work/scalar.out"
			printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$work/scalar.err"
		done
	done
	if [ "$host" = Darwin:arm64 ] && [ "$backend" = native ]; then
		MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$work/cache" "$compiler" build \
			"$root/tests/toolchain/fixtures/arm64_scalar_callback" --stdlib "$stdlib" \
			-Obalanced --force -o "$work/scalar.o" > "$work/scalar.object.log" 2>&1 || {
			cat "$work/scalar.object.log" >&2; exit 1;
		}
		objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
		"$objdump" -dr --disassemble-symbols=_scalarCallbackHomes "$work/scalar.o" > "$work/scalar.dis"
		calls=$(awk '/blr[[:space:]]+x9/ { count++ } END { print count+0 }' "$work/scalar.dis")
		[ "$calls" = 2 ]
		if grep -Eq 'str[[:space:]]+x(19|2[0-7]),' "$work/scalar.dis"; then
			cat "$work/scalar.dis" >&2; echo 'callback-live words acquired preserved registers' >&2; exit 1
		fi
	fi
done
