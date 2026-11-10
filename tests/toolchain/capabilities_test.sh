#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
self=${2:-}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-capabilities.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "CAP-1: $*" >&2
	exit 1
}

opt=${LLVM_OPT:-$(command -v opt || true)}
if [ -z "$opt" ]; then
	for candidate in /opt/homebrew/opt/llvm/bin/opt /usr/local/opt/llvm/bin/opt /usr/lib/llvm-23/bin/opt; do
		if [ -x "$candidate" ]; then opt=$candidate; break; fi
	done
fi
[ -x "$seed" ] || fail "bootstrap compiler not found: $seed"
[ -x "$opt" ] || fail "LLVM opt not found"
llc=${LLVM_LLC:-$(dirname -- "$opt")/llc}
[ -x "$llc" ] || fail "LLVM llc not found"

unset MEH_RUNTIME MEH_RUNTIME_LIB
if [ -z "$self" ]; then
	self="$tmp/mehc"
	if ! MEH_CACHE_DIR="$tmp/bootstrap-cache" "$seed" build "$root/mehc" \
		--stdlib "$root/stdlib" -o "$self" --force > "$tmp/bootstrap.log" 2>&1; then
		cat "$tmp/bootstrap.log" >&2
		fail "could not bootstrap the self-hosted compiler"
	fi
fi
[ -x "$self" ] || fail "self-hosted compiler not found: $self"

mkdir -p "$tmp/fixtures"
cp -R "$root/tests/capabilities/." "$tmp/fixtures/"
mkdir -p "$tmp/fixtures/ast"
cat > "$tmp/fixtures/ast/main.meh" <<'MEH'
interface Named { fn Name() string }
capability Both { Named }
mut astCounter:int64 = 1
fn accepts[T:Both](value:T) bool { return value has Both }
fn main() { has = nil has Named }
MEH
mkdir -p "$tmp/fixtures/wide"
{
	printf '@mod aaacapwide\n'
	for ((i=0; i<70; i++)); do
		case "$i" in
			0) printf 'interface I00 { fn A() int64 }\n' ;;
			63) printf 'interface I63 { fn D() int64 }\n' ;;
			64) printf 'interface I64 { fn B() int64 }\n' ;;
			69) printf 'interface I69 { fn C() int64 }\n' ;;
			*) printf 'interface I%02d {}\n' "$i" ;;
		esac
	done
	cat <<'MEH'
capability Wide { I00 I63 I64 I69 }
class WideFull { fn A() int64 { ret 1 }; fn B() int64 { ret 2 }; fn C() int64 { ret 3 }; fn D() int64 { ret 4 } }
class MissingLow { fn A() int64 { ret 1 }; fn B() int64 { ret 2 }; fn C() int64 { ret 3 } }
class MissingHigh { fn A() int64 { ret 1 }; fn B() int64 { ret 2 }; fn D() int64 { ret 4 } }
fn WideDynamic(value:I01) bool { ret value has Wide }
fn view(kind:int64) I01
{
	if kind == 0 { ret new WideFull }
	if kind == 1 { ret new MissingLow }
	ret new MissingHigh
}
fn main()
{
	if !WideDynamic(view(0)) { exit(1) }
	if WideDynamic(view(1)) or WideDynamic(view(2)) { exit(2) }
	if view(1) has I63 or !(view(1) has I69) { exit(3) }
	if !(view(2) has I63) or view(2) has I69 { exit(4) }
	full = new WideFull
	first:I01 = full
	last:I69 = full
	if !(first has Wide) or !(last has Wide) or last.C() != 3 { exit(5) }
	println("CAP-1 wide ok")
}
MEH
} > "$tmp/fixtures/wide/main.meh"
mkdir -p "$tmp/fixtures/reordered"
awk '/^interface I/ { declarations[++count] = $0; next }
	/^capability Wide/ { for (i = count; i > 0; i--) print declarations[i] }
	{ print }' "$tmp/fixtures/wide/main.meh" > "$tmp/fixtures/reordered/main.meh"

compile_run()
{
	local fixture=$1 optimisation=$2 expected=$3
	local output="$tmp/$label-$fixture-${optimisation#-O}"
	if ! "$compiler" build "$tmp/fixtures/$fixture/main.meh" "$optimisation" \
		-o "$output" --force > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		fail "$label could not build $fixture ($optimisation)"
	fi
	if command -v nm >/dev/null 2>&1 && nm -u "$output" 2>/dev/null | grep -qi 'tsan'; then
		fail "$label linked ordinary $fixture ($optimisation) with ThreadSanitizer"
	fi
	if ! "$output" > "$tmp/run.log" 2>&1; then
		cat "$tmp/run.log" >&2
		fail "$label failed $fixture ($optimisation)"
	fi
	rg -Fxq "$expected" "$tmp/run.log" || { cat "$tmp/run.log" >&2; fail "unexpected $fixture output"; }
}

reject()
{
	local name=$1 source=$2 diagnostic=$3
	mkdir -p "$tmp/reject/$name"
	printf '%s\n' 'interface I { fn Do() int64 }' 'capability C { I }' \
		'class Good { fn Do() int64 { ret 1 } }' "$source" > "$tmp/reject/$name/main.meh"
	if "$compiler" check "$tmp/reject/$name/main.meh" > "$tmp/reject.log" 2>&1; then
		fail "$label accepted $name"
	fi
	rg -q "$diagnostic" "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; fail "$label gave the wrong diagnostic for $name"; }
}

emit_ir()
{
	local fixture=$1 output=$2
	shift 2
	if ! "$compiler" emit-ir "$tmp/fixtures/$fixture/main.meh" "$raw_optimisation" --profile-symbols "$@" \
		-o "$output" --force > "$tmp/ir.log" 2>&1; then
		cat "$tmp/ir.log" >&2
		fail "$label could not emit $fixture IR"
	fi
	"$opt" -passes=verify -disable-output "$output" || fail "$label emitted invalid IR"
}

function_ir()
{
	awk -v name="$1" '/^define / && index($0, name) { active=1 } active { print } active && /^}/ { exit }' "$2"
}

reject_import()
{
	local name=$1 source=$2 diagnostic=$3
	local fixture="$tmp/import-reject/$name"
	mkdir -p "$fixture"
	cp -R "$tmp/fixtures/imports/caps" "$fixture/caps"
	printf '%s\n' "$source" > "$fixture/main.meh"
	if "$compiler" check "$fixture/main.meh" > "$tmp/reject.log" 2>&1; then fail "$label accepted imported $name"; fi
	rg -q "$diagnostic" "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; fail "$label gave the wrong imported $name diagnostic"; }
}

for label in stage1 stage2; do
	compiler=$seed
	if [ "$label" = stage2 ]; then compiler=$self; fi
	export MEH_CACHE_DIR="$tmp/$label-cache"
	raw_optimisation=--opt=none
	size_optimisation=--opt=size
	optimisations='--opt=debug --opt=size'
	if [ "$label" = stage1 ]; then raw_optimisation=-O0; size_optimisation=-Os; optimisations='-O0 -O1 -Os'; fi
	for optimisation in $optimisations; do
		compile_run runtime "$optimisation" 'CAP-1 runtime ok'
		compile_run imports "$optimisation" 'CAP-1 imports ok'
		compile_run wide "$optimisation" 'CAP-1 wide ok'
	done
	compile_run syntax "$size_optimisation" 'CAP-1 syntax ok'
	"$compiler" dump-ast "$tmp/fixtures/ast/main.meh" > "$tmp/$label.ast"
	rg -q 'capability Both' "$tmp/$label.ast" || fail "capability absent from AST dump"
	rg -q 'expr binary op=has' "$tmp/$label.ast" || fail "has absent from AST dump"
	rg -q 'global name=astCounter type=int64' "$tmp/$label.ast" || fail "global absent from AST dump"

	reject empty 'capability Empty {}' 'at least one'
	reject duplicate 'capability Twice { I I }' 'duplicate interface'
	reject composition 'capability Composed { C }' 'must name an interface'
	reject negative 'capability Negative { !I }' 'positive interface'
	reject methods 'capability Methods { fn Do() int64 }' 'positive interface'
	reject unknown_member 'capability Unknown { Missing }' 'must name an interface'
	reject class_member 'capability Bad { Good }' 'must name an interface'
	reject duplicate_name 'capability C { I }' 'duplicate'
	reject primitive 'fn main() { result = 1 has C }' 'left side'
	reject boolean 'fn main() { result = true has C }' 'left side'
	reject string 'fn main() { result = "text" has C }' 'left side'
	reject inline 'struct Inline {}; fn main() { item = new Inline; result = item has C }' 'left side'
	reject rhs_class 'fn main() { item = new Good; result = item has Good }' 'right side'
	reject rhs_primitive 'fn main() { item = new Good; result = item has int64 }' 'right side'
	reject rhs_enum 'enum Mode { One }; fn main() { item = new Good; result = item has Mode }' 'right side'
	reject rhs_value 'fn main() { item = new Good; other = true; result = item has other }' 'right side'
	reject value_type 'fn main() { item:C = nil }' 'unknown type|cannot initialise'
	reject list_type 'fn main() { items:[]C = [] }' 'unknown type|cannot initialise'
	reject generic_value_type 'fn invalid[T](item:C) {}' 'capability.*value type'
	reject construction 'fn main() { item = new C }' 'unknown|not a class|cannot construct'
	reject explicit 'class Bad {}; fn need[T:C](x:T) {}; fn main() { need[Bad](new Bad) }' 'missing or incompatible'
	reject inferred 'class Bad {}; fn need[T:C](x:T) {}; fn main() { need(new Bad) }' 'missing or incompatible'
	reject hidden 'interface Broad {}; fn need[T:C](x:T) {}; fn main() { x:Broad = new Good; need(x) }' 'missing or incompatible'
	reject hidden_explicit 'interface Broad {}; fn need[T:C](x:T) {}; fn main() { x:Broad = new Good; need[Broad](x) }' 'missing or incompatible'
	reject incompatible 'class Bad { fn Do() string { ret "bad" } }; fn need[T:C](x:T) {}; fn main() { need(new Bad) }' 'missing or incompatible'
	reject no_narrowing 'interface Broad {}; fn main() { x:Broad = new Good; if x has C { x.Do() } }' 'has no method'
	reject_import explicit $'@inc caps\nclass Bad {}\nfn need[T:caps.Labelled](x:T) {}\nfn main() { need[Bad](new Bad) }' 'missing or incompatible'
	reject_import inferred $'@inc caps\nclass Bad {}\nfn need[T:caps.Labelled](x:T) {}\nfn main() { need(new Bad) }' 'missing or incompatible'
	reject_import bare_has $'@inc caps\nfn main() { result = nil has caps.Labelled }' 'requires qualification'
	reject_import bare_constraint $'@inc caps\nfn need[T:Labelled](x:T) {}' 'requires qualification'
	reject_import duplicate $'@inc caps\ncapability Twice { View caps.View }' 'duplicate interface'
	reject_import composition $'@inc caps\ncapability Nested { caps.Labelled }' 'must name an interface'
	reject_import value_type $'@inc caps\nfn main() { value:caps.Labelled = nil }' 'unknown type|cannot initialise'

	ir="$tmp/$label.ll"
	emit_ir ir "$ir"
	function_ir StaticYes "$ir" > "$tmp/yes.ll"
	function_ir StaticNo "$ir" > "$tmp/no.ll"
	function_ir Dynamic "$ir" > "$tmp/dynamic.ll"
	function_ir FoldedEffect "$ir" > "$tmp/effect.ll"
	rg -q 'icmp ne ptr .*null' "$tmp/yes.ll" || fail "$label lost the static nil check"
	if rg -q 'has.check|getelementptr ptr' "$tmp/yes.ll" "$tmp/no.ll"; then fail "$label emitted metadata checks for concrete classes"; fi
	rg -q 'ret i1 false' "$tmp/no.ll" || fail "$label did not fold impossible membership"
	[ "$(rg -c 'call .*MakeFull' "$tmp/effect.ll")" = 1 ] || fail "$label did not evaluate the folded operand exactly once"
	rg -q 'ret i1 false' "$tmp/effect.ll" || fail "$label lost static folding with effects"
	rg -q 'br i1 .*label %has.check' "$tmp/dynamic.ll" || fail "$label lost the dynamic nil guard"
	rg -q 'and i64' "$tmp/dynamic.ll" || fail "$label omitted the membership mask"
	if awk '/^has.check/ { exit } { print }' "$tmp/dynamic.ll" | rg -q 'getelementptr ptr'; then fail "$label reads metadata before guarding nil"; fi
	rg -q '^%meh.iface = type \{ ptr, ptr \}' "$ir" || fail "$label changed interface layout"
	rg -q '^%Full = type \{ i32, i64 \}' "$ir" || fail "$label changed class layout"
	for view in Any Named; do
		rg -q "^@itab\.$view\.Full = .*ptr @iface.descriptor.Full\]" "$ir" || fail "$label does not share descriptors between views"
	done
	[ "$(rg -c '^@iface.descriptor.Full = ' "$ir")" = 1 ] || fail "$label duplicated class metadata"
	emit_ir wide "$tmp/wide.ll"
	function_ir WideDynamic "$tmp/wide.ll" > "$tmp/wide-function.ll"
	rg -q 'and i64 .*, -9223372036854775807' "$tmp/wide-function.ll" || fail "$label missed bit 63"
	rg -q 'and i64 .*, 33' "$tmp/wide-function.ll" || fail "$label missed the second mask word"
	emit_ir reordered "$tmp/reordered.ll"
	rg '^@iface.descriptor\.' "$tmp/wide.ll" | sort > "$tmp/original-descriptors"
	rg '^@iface.descriptor\.' "$tmp/reordered.ll" | sort > "$tmp/reordered-descriptors"
	diff -u "$tmp/original-descriptors" "$tmp/reordered-descriptors" || fail "$label assigns bits by declaration order"

	for target in x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu x86_64-unknown-freebsd aarch64-unknown-freebsd x86_64-unknown-netbsd aarch64-unknown-netbsd x86_64-unknown-openbsd aarch64-unknown-openbsd x86_64-apple-darwin aarch64-apple-darwin wasm32-unknown-wasi; do
		echo "CAP-1: $label compiling $target"
		emit_ir ir "$tmp/target.ll" -T "$target"
		"$llc" -filetype=obj "$tmp/target.ll" -o "$tmp/target.o" || fail "$label could not compile $target"
	done
	echo "CAP-1: $label runtime, rejection, syntax, IR and target checks passed"
done

diff -u "$tmp/stage1.ast" "$tmp/stage2.ast" || fail "compiler AST dumps disagree"
if ! "$self" script "$tmp/fixtures/script/main.meh" > "$tmp/script.log" 2>&1; then
	cat "$tmp/script.log" >&2
	fail "self-hosted compiler could not run capability script"
fi
rg -Fxq 'CAP-1 script ok' "$tmp/script.log" || { cat "$tmp/script.log" >&2; fail "unexpected capability script output"; }
echo 'CAP-1: all acceptance checks passed'
