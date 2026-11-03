#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: type_declarations_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-type-declarations.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "type declaration artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] && [ -x "$compiler" ] || exit 1
declaration()
{
	case "$1" in
		enum|variant) printf '%s Value { Entry }\n' "$1" ;;
		*) printf '%s Value {}\n' "$1" ;;
	esac
}
reject()
{
	status=0
	"$timeout" -k 2 30 "$compiler" check "$1" --stdlib "$root/stdlib" > "$tmp/output" 2>&1 || status=$?
	[ "$status" -eq 1 ] && grep -Fq "duplicate type 'Value' in module '$2'" "$tmp/output" && grep -Fq "$3" "$tmp/output" || {
		cat "$tmp/output" >&2; echo "unexpected duplicate type status $status: $1" >&2; exit 1
	}
}
mkdir -p "$tmp/project/broken"
printf '@inc ./broken\nfn main() {}\n' > "$tmp/project/main.meh"
while read -r first second; do
	declaration "$first" > "$tmp/input.meh"
	declaration "$second" >> "$tmp/input.meh"
	printf 'fn main() {}\n' >> "$tmp/input.meh"
	printf '@mod broken\n' > "$tmp/project/broken/types.meh"
	declaration "$first" >> "$tmp/project/broken/types.meh"
	declaration "$second" >> "$tmp/project/broken/types.meh"
	reject "$tmp/input.meh" main 'input.meh:2:1'
	reject "$tmp/project/main.meh" broken 'types.meh:3:1'
done <<'CASES'
struct struct
class class
union union
variant variant
enum enum
interface interface
capability capability
struct interface
interface struct
struct enum
enum struct
struct capability
capability struct
interface enum
enum interface
class union
union class
variant interface
interface variant
capability enum
enum capability
CASES
rm "$tmp/project/broken/types.meh"
for kind in struct class union variant enum interface capability; do
	for file in first second; do
		printf '@mod broken\n' > "$tmp/project/broken/$file.meh"
		declaration "$kind" >> "$tmp/project/broken/$file.meh"
	done
	reject "$tmp/project/main.meh" broken 'second.meh:2:1'
done
printf 'type declarations ok\n' > "$tmp/expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" build "$root/tests/toolchain/fixtures/type_declarations" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib $linker --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
	MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/$backend" > "$tmp/$backend.out" 2> "$tmp/$backend.err" || {
		cat "$tmp/$backend.out" "$tmp/$backend.err" >&2; exit 1
	}
	cmp "$tmp/expected" "$tmp/$backend.out"
	cmp "$tmp/leaks" "$tmp/$backend.err"
done
echo 'type declarations: root/import/sibling rejection and native/LLVM module isolation pass with zero leaks'
