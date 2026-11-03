#!/bin/sh
# Check canonical records independently of interface-table construction.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-conformance-records.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
sed '/^fn ConformanceTypeIds(/,$d' "$root/mehc/compiler/conformance_metadata.meh" > "$work/keys.meh"
sed -n '/^fn SortStrings(/,/^}/p' "$root/mehc/compiler/a_types.meh" >> "$work/keys.meh"
cat > "$work/main.meh" <<'MEH'
@mod compiler
class SType { kind:int64; width:int64; name:string }
class FnSig { params:[]SType; results:[]SType }
fn typ(kind:int64, width:int64, name:string) SType
{
	value = new SType; value.kind = kind; value.width = width; value.name = name; ret value
}
fn main()
{
	identities = new map[string]string
	identities["A"] = "idA"
	identities["Generic[A]"] = "idG"
	identities["Alias"] = "idG"
	names = ["", "A", "AB", "Alias", "Generic[A]", "list:Generic[A]", "fn:A>Generic[A]"]
	kinds = [int64(1),1,1,1,1,2,3]
	widths = [int64(64),0,0,0,0,0,0]
	expected = ["1:64:N0:", "1:0:T3:idA", "1:0:N2:AB", "1:0:T3:idG", "1:0:T3:idG", "2:0:N4:listD58:T3:idG", "3:0:N2:fnD58:T3:idAD62:T3:idG"]
	for i = 0; i < len(names); i += 1
	{
		actual = ConformanceTypeKey(typ(kinds[i], widths[i], names[i]), identities)
		if actual != expected[i] { eprintln("conformance key {}: {} expected {}", names[i], actual, expected[i]); exit(1) }
	}
	methods = new map[string]FnSig
	empty = new FnSig
	empty.params = new []SType; empty.results = new []SType
	methods["a"] = empty
	scalar = new FnSig
	scalar.params = [typ(1,64,"")]; scalar.results = new []SType
	methods["ab"] = scalar
	keys = ConformanceMethodKeys(methods, identities)
	if len(keys) != 2 or keys[0] != "1:a0:0:" or keys[1] != "2:ab1:8:1:64:N0:0:" { eprintln("method record boundaries changed"); exit(2) }
	println("conformance records ok")
}
MEH
MEH_BACKEND= MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$work/test" > "$work/build.log" 2>&1 || { cat "$work/build.log" >&2; exit 1; }
MEH_LEAK=1 "$work/test" > "$work/run.log" 2>&1 || { cat "$work/run.log" >&2; exit 1; }
cat "$work/run.log"
grep -q '^meh leak report: 0 object(s) never freed' "$work/run.log"
