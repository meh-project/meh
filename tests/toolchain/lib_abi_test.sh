#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
runtime_abi=$(awk '/^const MehRuntimeABIVersion:int64 = / { print $NF }' "$root/mehc/compiler/abi.meh")
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-lib-abi.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"

fail()
{
	echo "lib_abi: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

library_name()
{
	case "$(uname -s)" in
	Darwin) echo "lib$1.dylib" ;;
	*) echo "lib$1.so" ;;
	esac
}

# A library with managed ABI values and one intentionally unsupported export.
maths="$tmp/maths"
mkdir -p "$maths"
cat >"$maths/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/maths")
	lib = p.SharedLibrary("maths")
	lib.Source("maths.meh")
	consumer = p.Binary("handle_consumer")
	consumer.Source("handle_consumer.meh")
	mehk.AddProject(p)
}
EOF
cat >"$maths/maths.meh" <<'EOF'
@mod maths

struct Vec
{
	x:int64
	y:int64
}

struct Line
{
	from:Vec
	to:Vec
	weight:float64
	active:bool
}

struct Blob
{
	name:string
	count:int64
}

struct Envelope
{
	blob:Blob
	label:string
}

class Token
{
	value:int64
	fn Value() int64
	{
		ret self.value
	}
}

interface Rater
{
	fn Value() int64
}

fn Add(a:int64, b:int64) int64
{
	ret a + b
}

fn Dot(a:Vec, b:Vec) float64
{
	ret float(a.x * b.x + a.y * b.y)
}

fn Weighted(l:Line) float64
{
	ret l.weight
}

fn Greeting() string
{
	ret "hi"
}

fn Make() Blob
{
	b = new Blob
	b.name = "payload"
	b.count = 42
	ret b
}

fn Wrap(b:Blob) Envelope
{
	e = new Envelope
	e.blob = b
	e.label = "wrapped"
	ret e
}

fn AnyNumber() any { ret 42 }
fn AnyText() any { ret "hello" }
fn EchoAny(value:any) any { ret value }
fn AnyBlob() any { b = Make(); ret b }
fn MaybeAny(ok:bool) any
{
	if !ok { ret nil }
	ret "present"
}
fn BorrowAny(value:borrow any) borrow(value) any { ret value }
fn TakeAny(value:take any) any { ret value }
fn ShareAny(value:shared any) any { ret value }
fn SyncAny(value:sync any) any { ret value }
fn BorrowBlob(value:borrow Blob) borrow(value) Blob { ret value }
fn BlobCount(value:borrow Blob) int64 { ret value.count }
fn AnyToken() any { token = NewToken(7); ret token }
fn AnyNumbers() any { ret Numbers() }
fn AnyRater() any { ret NewRater(8) }
fn AnyFailure() any { ret error("boxed error") }
fn AnyMailbox() any { mailbox = Mailbox(); ret take(mailbox) }

fn NewToken(value:int64) Token
{
	token = new Token
	token.value = value
	ret token
}

fn TokenValue(token:Token) int64
{
	ret token.value
}

fn NewRater(value:int64) Rater
{
	token = new Token
	token.value = value
	ret token
}

fn Echo(value:string) string
{
	ret value
}

fn Problem(ok:bool) error
{
	if ok { ret nil }
	ret error("problem")
}

fn Numbers() []int64
{
	values = new([]int64)
	append(values, 20)
	append(values, 22)
	ret values
}

fn Names() map[string]int64
{
	values = new(map[string]int64)
	values["answer"] = 42
	ret values
}

fn Labels() set[string]
{
	values = new(set[string])
	values.add("one")
	values.add("two")
	ret values
}

fn Mailbox() chan[int64]
{
	values = new(chan[int64], 1)
	values <- 42
	ret values
}
EOF
case "$(uname -s)" in
Darwin) maths_library=libmaths.dylib ;;
*) maths_library=libmaths.so ;;
esac
cat >"$maths/handle_consumer.meh" <<EOF
@dynlib "$maths_library"

class Token { value:int64 }

interface Rater { fn Value() int64 }
interface RaterView { fn Value() int64 }
interface EmptyView {}
capability GuaranteedRating { RaterView EmptyView }

extern fn NewToken(value:int64) Token
extern fn TokenValue(token:Token) int64
extern fn NewRater(value:int64) Rater
extern fn Echo(value:string) string
extern fn Problem(ok:bool) error
extern fn Numbers() []int64
extern fn Names() map[string]int64
extern fn Labels() set[string]
extern fn Mailbox() chan[int64]

struct Blob
{
	name:string
	count:int64
}
struct Envelope
{
	blob:Blob
	label:string
}
extern fn Make() Blob
extern fn Wrap(b:Blob) Envelope
extern fn AnyNumber() any
extern fn AnyText() any
extern fn EchoAny(value:any) any
extern fn AnyBlob() any
extern fn MaybeAny(ok:bool) any
extern fn BorrowAny(value:borrow any) borrow(value) any
extern fn TakeAny(value:take any) any
extern fn ShareAny(value:shared any) any
extern fn SyncAny(value:sync any) any
extern fn BorrowBlob(value:borrow Blob) borrow(value) Blob
extern fn BlobCount(value:borrow Blob) int64
extern fn AnyToken() any
extern fn AnyNumbers() any
extern fn AnyRater() any
extern fn AnyFailure() any
extern fn AnyMailbox() any

fn CheckBorrow(source:any) bool
{
	borrowed = BorrowAny(source)
	ret borrowed != nil
}

fn CheckBorrowBlob(source:Blob) bool
{
	borrowed = BorrowBlob(source)
	ret borrowed.count == 42
}

fn main()
{
	token = NewToken(42)
	if TokenValue(token) != 42 { exit(1) }
	rater = NewRater(9)
	if rater.Value() != 9 { exit(1) }
	if !(rater has Rater) or !(rater has GuaranteedRating) { exit(1) }
	emptyRater:Rater = nil
	if emptyRater has Rater or emptyRater has GuaranteedRating { exit(1) }
	if !(NewRater(10) has GuaranteedRating) { exit(1) }
	if Echo("shared") != "shared" { exit(1) }
	if Problem(true) != nil { exit(1) }
	failure = Problem(false)
	if failure == nil or format("{}", failure) != "problem" { exit(1) }
	values = Numbers()
	if len(values) != 2 or values[0] != 20 or values[1] != 22 { exit(1) }
	names = Names()
	if names["answer"] != 42 { exit(1) }
	labels = Labels()
	if len(labels) != 2 { exit(1) }
	mailbox = Mailbox()
	if <-mailbox != 42 { exit(1) }
	free(mailbox)
	b = Make()
	if b.name != "payload" or b.count != 42 { exit(1) }
	e = Wrap(b)
	if e.blob.count != 42 or e.label != "wrapped" { exit(1) }
	if !CheckBorrowBlob(b) or BlobCount(Make()) != 42 { exit(1) }
	valuesAny = new(map[string]any)
	valuesAny["number"] = AnyNumber()
	valuesAny["text"] = EchoAny(AnyText())
	valuesAny["blob"] = AnyBlob()
	valuesAny["token"] = AnyToken()
	valuesAny["numbers"] = AnyNumbers()
	valuesAny["rater"] = AnyRater()
	valuesAny["failure"] = AnyFailure()
	valuesAny["mail"] = AnyMailbox()
	if MaybeAny(false) != nil or MaybeAny(true) == nil { exit(1) }
	b = Make()
	e = Wrap(b)
	b = Make()
	e = Wrap(b)
	number, numberOK = valuesAny["number":int64]
	message, messageOK = valuesAny["text":string]
	blobValue, blobOK = valuesAny["blob":Blob]
	_, wrongBlobOK = valuesAny["blob":Envelope]
	if !numberOK or number != 42 or !messageOK or message != "hello" { exit(1) }
	if !blobOK or blobValue.name != "payload" or wrongBlobOK { exit(1) }
	boxedToken, tokenOK = valuesAny["token":Token]
	boxedNumbers, numbersOK = valuesAny["numbers":[]int64]
	boxedRater, raterOK = valuesAny["rater":Rater]
	boxedFailure, failureOK = valuesAny["failure":error]
	boxedMail, mailOK = valuesAny["mail":chan[int64]]
	if !tokenOK or TokenValue(boxedToken) != 7 or !numbersOK or len(boxedNumbers) != 2 { exit(1) }
	if !raterOK or boxedRater.Value() != 8 or !failureOK or boxedFailure == nil { exit(1) }
	if !mailOK or <-boxedMail != 42 { exit(1) }
	for i = 0; i < 20; i += 1
	{
		source = AnyText()
		if !CheckBorrow(source) { exit(1) }
		shared = ShareAny(source)
		synced = SyncAny(source)
		transferred = TakeAny(take(source))
		valuesAny["shared"] = shared
		valuesAny["synced"] = synced
		valuesAny["transferred"] = transferred
		text, ok = valuesAny["transferred":string]
		if !ok or text != "hello" { exit(1) }
	}
	free(valuesAny)
}
EOF

"$compiler" build "$maths" --stdlib "$root/stdlib" --shared-runtime external --runtime full --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "library build failed"
}
lib="$maths/$(library_name maths)"
[ -f "$lib" ] || fail "shared library missing: $lib"

"$compiler" lib abi "$lib" >"$tmp/abi.json" 2>"$tmp/abi.err" || {
	cat "$tmp/abi.err" >&2
	fail "mehc lib abi failed"
}

grep -q '"schema":"meh-shared-abi/v1"' "$tmp/abi.json" || fail "schema missing"
grep -q '"sharedAbi":9' "$tmp/abi.json" || fail "shared ABI version missing"
grep -q "\"requiresRuntimeAbi\":$runtime_abi" "$tmp/abi.json" || fail "runtime ABI requirement missing"
grep -q '"modulePath":"example.com/acme/maths"' "$tmp/abi.json" || fail "module path missing"
grep -q '"typeId":"example.com/acme/maths#Vec@9"' "$tmp/abi.json" || fail "Vec identity missing"
grep -q '"name":"Vec","size":16,"align":8' "$tmp/abi.json" || fail "Vec layout missing"
grep -q '"name":"Line","size":32,"align":8' "$tmp/abi.json" || fail "Line layout missing"
grep -q '"layoutHash":"' "$tmp/abi.json" || fail "layout hash missing"
grep -q '"name":"Add","symbol":"maths.Add","abiSymbol":"meh.abi.9.maths.Add"' "$tmp/abi.json" || fail "Add export missing"
grep -q '"kind":"handle","type":"Token","typeId":"example.com/acme/maths#handle:Token@9","ownership":"take"' "$tmp/abi.json" || fail "Token handle contract missing"
grep -q '"kind":"interface","type":"Rater","typeId":"example.com/acme/maths#interface:Rater@9","ownership":"take"' "$tmp/abi.json" || fail "Rater interface contract missing"
grep -q '"kind":"interface","typeId":"example.com/acme/maths#interface:Rater@9","name":"Rater","layoutHash":"' "$tmp/abi.json" || fail "Rater interface layout missing"
	grep -q '"kind":"string","type":"string","ownership":"take","retain":"mehfn.strRetain","release":"mehfn.strRelease"' "$tmp/abi.json" || fail "string contract missing"
	grep -q '"kind":"error","type":"error","ownership":"take","nil":true,"retain":"mehfn.strRetain","release":"mehfn.strRelease"' "$tmp/abi.json" || fail "error contract missing"
	grep -q '"kind":"list","type":"list:int64","typeId":"example.com/acme/maths#container:list:int64@9","ownership":"take","retain":"mehfn.listRetain","release":"mehfn.listRelease"' "$tmp/abi.json" || fail "list contract missing"
	grep -q '"kind":"map","type":"map:string:int64","typeId":"example.com/acme/maths#container:map:string:int64@9","ownership":"take","retain":"mehfn.mapRetain","release":"mehfn.mapRelease"' "$tmp/abi.json" || fail "map contract missing"
	grep -q '"kind":"set","type":"set:string","typeId":"example.com/acme/maths#container:set:string@9","ownership":"take","retain":"mehfn.setRetain","release":"mehfn.setRelease"' "$tmp/abi.json" || fail "set contract missing"
	grep -q '"kind":"channel","type":"chan:int64","typeId":"example.com/acme/maths#container:chan:int64@9","ownership":"take","retain":"","release":"mehfn.chanFree"' "$tmp/abi.json" || fail "channel contract missing"
grep -q '"name":"Dot"' "$tmp/abi.json" || fail "Dot export missing"
grep -q '"name":"Weighted"' "$tmp/abi.json" || fail "Weighted export missing"
if command -v nm >/dev/null 2>&1; then
	nm "$lib" 2>/dev/null | grep -q 'meh\.abi\.9\.maths\.Add' || fail "Meh ABI symbol missing from the library"
fi
grep -q '"name":"Greeting"' "$tmp/abi.json" || fail "string export missing from the Meh ABI"
grep -q '"name":"Blob"' "$tmp/abi.json" || fail "managed struct layout missing"
grep -q '"name":"Make"' "$tmp/abi.json" || fail "managed struct export missing"
grep -q '"kind":"any","type":"any","ownership":"take","representation":"{box,providerTable}"' "$tmp/abi.json" || fail "any contract missing"
grep -q '"name":"Envelope","size":16,"align":8' "$tmp/abi.json" || fail "nested managed struct layout missing"
grep -q '"kind":"struct-pointer","type":"Blob"' "$tmp/abi.json" || fail "nested struct pointer representation missing"
grep -q '"name":"AnyBlob"' "$tmp/abi.json" || fail "any payload export missing"

"$maths/handle_consumer" || fail "managed ABI consumer failed"
MEH_LEAK=1 "$maths/handle_consumer" >"$tmp/leak.log" 2>&1 || {
	cat "$tmp/leak.log" >&2
	fail "managed ABI leak check failed"
}
grep -q '^meh leak report: 0 object(s) never freed' "$tmp/leak.log" || {
	cat "$tmp/leak.log" >&2
	fail "managed ABI leaked across calls"
}

# A C-only library has no ABI-safe exports and must embed no contract.
conly="$tmp/conly"
mkdir -p "$conly"
cat >"$conly/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/conly")
	lib = p.SharedLibrary("conly")
	lib.Source("conly.meh")
	mehk.AddProject(p)
}
EOF
cat >"$conly/conly.meh" <<'EOF'
@mod conly

struct Blob
{
	name:string
}

fn hello() Blob
{
	ret new Blob
}
EOF
"$compiler" build "$conly" --stdlib "$root/stdlib" --force >"$tmp/cbuild.log" 2>&1 || {
	cat "$tmp/cbuild.log" >&2
	fail "C-only library build failed"
}
clib="$conly/$(library_name conly)"
if "$compiler" lib abi "$clib" >"$tmp/cabi.json" 2>"$tmp/cabi.err"; then
	fail "C-only library reported a Meh ABI contract"
fi
grep -q 'no embedded Meh ABI contract' "$tmp/cabi.err" || fail "missing no-contract diagnostic"

find_tool()
{
	name=$1
	for candidate in "$(command -v "$name" 2>/dev/null || true)" \
		"/opt/homebrew/opt/llvm/bin/$name" \
		"/opt/homebrew/opt/llvm@23/bin/$name" \
		"/usr/local/opt/llvm/bin/$name" \
		"/usr/lib/llvm-23/bin/$name"
	do
		if [ -x "$candidate" ]; then
			echo "$candidate"
			return 0
		fi
	done
	fail "LLVM $name not found"
}

expect_rejection()
{
	source=$1
	pattern=$2
	if "$compiler" build "$source" --stdlib "$root/stdlib" --runtime full -o "$tmp/rejected" --force >"$tmp/rejected.log" 2>&1; then
		fail "invalid @dynlib consumer unexpectedly built: $source"
	fi
	grep -q "$pattern" "$tmp/rejected.log" || {
		cat "$tmp/rejected.log" >&2
		fail "build diagnostic did not contain: $pattern"
	}
	if "$compiler" check "$source" --stdlib "$root/stdlib" >"$tmp/check.log" 2>&1; then
		fail "invalid @dynlib consumer unexpectedly checked: $source"
	fi
	grep -q "$pattern" "$tmp/check.log" || {
		cat "$tmp/check.log" >&2
		fail "check diagnostic did not contain: $pattern"
	}
}

# @dynlib paths are relative to the source that declares them. Build a scalar
# consumer from a sibling directory, inspect its ABI reference, then run it.
scalar="$tmp/scalar"
mkdir -p "$scalar"
cat >"$scalar/consumer.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

extern fn Add(a:int64, b:int64) int64

fn main()
{
	if Add(19, 23) != 42 { exit(1) }
}
EOF
sed "s/LIBRARY/$(library_name maths)/" "$scalar/consumer.meh" >"$scalar/consumer.tmp"
mv "$scalar/consumer.tmp" "$scalar/consumer.meh"
"$compiler" build "$scalar/consumer.meh" --stdlib "$root/stdlib" --runtime full -o "$scalar/consumer" --force >"$tmp/scalar.log" 2>&1 || {
	cat "$tmp/scalar.log" >&2
	fail "scalar @dynlib consumer build failed"
}
if command -v nm >/dev/null 2>&1; then
	nm "$scalar/consumer" 2>/dev/null | grep -q 'meh\.abi\.9\.maths\.Add' || fail "consumer does not reference the Meh ABI symbol"
fi
"$scalar/consumer" || fail "scalar @dynlib consumer failed"

# A Meh shared library can itself depend on another Meh shared library. The
# final scalar consumer proves the dependency is linked and carries an rpath.
dependent="$tmp/dependent"
mkdir -p "$dependent"
cat >"$dependent/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/dependent")
	lib = p.SharedLibrary("dependent")
	lib.Source("dependent.meh")
	mehk.AddProject(p)
}
EOF
cat >"$dependent/dependent.meh" <<'EOF'
@mod dependent
@dynlib "../maths/LIBRARY"

extern fn Add(a:int64, b:int64) int64

fn Twice(n:int64) int64
{
	ret Add(n, n)
}
EOF
sed "s/LIBRARY/$(library_name maths)/" "$dependent/dependent.meh" >"$dependent/dependent.tmp"
mv "$dependent/dependent.tmp" "$dependent/dependent.meh"
"$compiler" build "$dependent" --stdlib "$root/stdlib" --runtime full --force >"$tmp/dependent.log" 2>&1 || {
	cat "$tmp/dependent.log" >&2
	fail "dependent @dynlib library build failed"
}
dependent_lib="$dependent/$(library_name dependent)"
[ -f "$dependent_lib" ] || fail "dependent shared library missing"

cat >"$scalar/transitive.meh" <<'EOF'
@dynlib "../dependent/LIBRARY"

extern fn Twice(n:int64) int64

fn main()
{
	if Twice(21) != 42 { exit(1) }
}
EOF
sed "s/LIBRARY/$(library_name dependent)/" "$scalar/transitive.meh" >"$scalar/transitive.tmp"
mv "$scalar/transitive.tmp" "$scalar/transitive.meh"
"$compiler" build "$scalar/transitive.meh" --stdlib "$root/stdlib" --runtime full -o "$scalar/transitive" --force >"$tmp/transitive.log" 2>&1 || {
	cat "$tmp/transitive.log" >&2
	fail "transitive @dynlib consumer build failed"
}
"$scalar/transitive" || fail "transitive @dynlib consumer failed"

# Validation is shared by build and check.
invalid="$tmp/invalid"
mkdir -p "$invalid"
cat >"$invalid/layout.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

struct Vec
{
	x:int64
	y:float64
}

extern fn Dot(a:Vec, b:Vec) float64
EOF
cat >"$invalid/managed.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

extern fn Add(a:string, b:int64) int64
EOF
cat >"$invalid/handle_ownership.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

class Token { value:int64 }

extern fn TokenValue(token:take Token) int64
EOF
cat >"$invalid/interface.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

interface Rater { fn Value() string }

extern fn NewRater(value:int64) Rater
EOF
cat >"$invalid/any_ownership.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

extern fn TakeAny(value:borrow any) any
EOF
cat >"$invalid/struct_ownership.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

struct Blob
{
	name:string
	count:int64
}
extern fn Make() take Blob
EOF
cat >"$invalid/nested_layout.meh" <<'EOF'
@dynlib "../maths/LIBRARY"

struct Blob
{
	name:string
	count:int64
}
struct Envelope
{
	blob:Blob
	label:int64
}
extern fn Wrap(b:Blob) Envelope
EOF
cat >"$invalid/no-contract.meh" <<'EOF'
@dynlib "../conly/LIBRARY"

extern fn Hello() string
EOF
for source in "$invalid/layout.meh" "$invalid/managed.meh" "$invalid/handle_ownership.meh" "$invalid/interface.meh" "$invalid/any_ownership.meh" "$invalid/struct_ownership.meh" "$invalid/nested_layout.meh"
do
	sed "s/LIBRARY/$(library_name maths)/" "$source" >"$source.tmp"
	mv "$source.tmp" "$source"
done
sed "s/LIBRARY/$(library_name conly)/" "$invalid/no-contract.meh" >"$invalid/no-contract.tmp"
mv "$invalid/no-contract.tmp" "$invalid/no-contract.meh"
expect_rejection "$invalid/layout.meh" 'layout hash.*exports'
expect_rejection "$invalid/managed.meh" 'string has incompatible ownership or runtime routines'
expect_rejection "$invalid/handle_ownership.meh" 'opaque handle Token has incompatible ownership'
expect_rejection "$invalid/interface.meh" 'opaque interface Rater has incompatible methods'
expect_rejection "$invalid/any_ownership.meh" 'any has incompatible representation or ownership'
expect_rejection "$invalid/struct_ownership.meh" 'struct Blob has incompatible ownership or release rule'
expect_rejection "$invalid/nested_layout.meh" 'layout hash.*exports'
expect_rejection "$invalid/no-contract.meh" 'has no embedded Meh ABI contract'

duplicate="$tmp/duplicate"
mkdir -p "$duplicate"
cp "$maths/maths.meh" "$duplicate/duplicate.meh"
cat >"$duplicate/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/duplicate")
	lib = p.SharedLibrary("duplicate")
	lib.Source("duplicate.meh")
	mehk.AddProject(p)
}
EOF
"$compiler" build "$duplicate" --stdlib "$root/stdlib" --runtime full --force >"$tmp/duplicate.log" 2>&1 || {
	cat "$tmp/duplicate.log" >&2
	fail "duplicate shared library build failed"
}
cat >"$invalid/duplicate.meh" <<'EOF'
@dynlib "../maths/MATHS"
@dynlib "../duplicate/DUPLICATE"

extern fn Add(a:int64, b:int64) int64
EOF
sed -e "s/MATHS/$(library_name maths)/" -e "s/DUPLICATE/$(library_name duplicate)/" "$invalid/duplicate.meh" >"$invalid/duplicate.tmp"
mv "$invalid/duplicate.tmp" "$invalid/duplicate.meh"
expect_rejection "$invalid/duplicate.meh" 'exported by more than one @dynlib library'

# Rewrite the contract in a copy of an actual linked library. This keeps
# version and target validation independent of compiler test-only switches.
llvm_objcopy=$(find_tool llvm-objcopy)
case "$(uname -s)" in
Darwin) abi_section='__DATA,__meh_abi' ;;
*) abi_section='.mehabi' ;;
esac
tr -d '\n' <"$tmp/abi.json" >"$tmp/contract.json"

rewrite_contract()
{
	field=$1
	value=$2
	output=$3
old=1
if [ "$field" = sharedAbi ]; then old=9; fi
if [ "$field" = requiresRuntimeAbi ]; then old=$runtime_abi; fi
	sed "s/\"$field\":$old/\"$field\":$value/" "$tmp/contract.json" >"$tmp/$field.json"
	[ "$(wc -c <"$tmp/$field.json")" = "$(wc -c <"$tmp/contract.json")" ] || fail "rewritten $field contract changed size"
	"$llvm_objcopy" --update-section "$abi_section=$tmp/$field.json" "$lib" "$output" || fail "could not rewrite $field contract"
}

rewrite_contract sharedAbi 8 "$tmp/bad-shared-abi"
future_runtime_abi=$((runtime_abi + 1))
old_runtime_abi=$((runtime_abi - 1))
rewrite_contract requiresRuntimeAbi "$future_runtime_abi" "$tmp/bad-runtime-abi"
rewrite_contract requiresRuntimeAbi "$old_runtime_abi" "$tmp/old-runtime-abi"
sed 's/"target":"./"target":"z/' "$tmp/contract.json" >"$tmp/target.json"
[ "$(wc -c <"$tmp/target.json")" = "$(wc -c <"$tmp/contract.json")" ] || fail "rewritten target contract changed size"
"$llvm_objcopy" --update-section "$abi_section=$tmp/target.json" "$lib" "$tmp/bad-target" || fail "could not rewrite target contract"

for kind in shared runtime old-runtime target
do
	case "$kind" in
	shared) library='../bad-shared-abi'; pattern='needs shared ABI 8' ;;
	runtime) library='../bad-runtime-abi'; pattern="needs runtime ABI $future_runtime_abi" ;;
	old-runtime) library='../old-runtime-abi'; pattern="needs runtime ABI $old_runtime_abi" ;;
	target) library='../bad-target'; pattern="targets 'z" ;;
	esac
	cat >"$invalid/$kind.meh" <<EOF
@dynlib "$library"

extern fn Add(a:int64, b:int64) int64
EOF
	expect_rejection "$invalid/$kind.meh" "$pattern"
done

echo "lib abi: ok"
