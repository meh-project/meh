#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-metadata.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "interface metadata: $*" >&2
	exit 1
}

# The last requirement crosses the 64-bit boundary. Two views of the same
# object must refer to one descriptor, including an empty interface view.
{
	# Sort this fixture's qualified interface names before prelude modules.
	printf '@mod aaacapabilities\n'
	i=0
	while [ "$i" -lt 65 ]; do
		printf 'interface I%02d {}\n' "$i"
		i=$((i + 1))
	done
	cat <<'MEH'
interface ZRequired { fn Value() int64 }
interface ZWrong { fn Value() string }
interface ZWrongParam { fn Value(arg:int64) int64 }
class Object {}
class Other {}
extend class Object
{
	fn Value() int64 { ret 7 }
}
fn main()
{
	object = new Object
	empty:I00 = object
	other:I00 = new Other
	value:ZRequired = object
	println("{}", value.Value())
}
MEH
} > "$tmp/metadata.meh"

if ! "$compiler" emit-ir "$tmp/metadata.meh" --opt=none --profile-symbols \
	-o "$tmp/metadata.ll" --force > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2
	fail "could not emit metadata fixture"
fi

descriptor=$(rg '^@iface.descriptor.Object = ' "$tmp/metadata.ll")
echo "$descriptor" | rg -q '\[2 x i64\] \[i64 (-1|18446744073709551615), i64 3\]' \
	|| fail "incorrect multiword conformance mask: $descriptor"
rg '^@iface.descriptor.Other = ' "$tmp/metadata.ll" \
	| rg -q '\[2 x i64\] \[i64 (-1|18446744073709551615), i64 1\]' \
	|| fail "class without Value has an incorrect mask"
for view in I00 ZRequired; do
	rg "^@itab\.$view\.Object = .*ptr @iface.descriptor.Object\]" "$tmp/metadata.ll" \
		> /dev/null || fail "$view does not share Object's descriptor"
done
rg -q '^%meh.iface = type \{ ptr, ptr \}' "$tmp/metadata.ll" \
	|| fail "interface value layout changed"
rg -q '^%Object = type \{ i32 \}' "$tmp/metadata.ll" \
	|| fail "class object layout changed"
if ! "$compiler" build "$tmp/metadata.meh" \
	-o "$tmp/metadata" --force > "$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2
	fail "could not build metadata fixture"
fi
[ "$("$tmp/metadata")" = 7 ] || fail "interface dispatch produced the wrong result"
echo "interface metadata: shared descriptors and multiword masks passed"
