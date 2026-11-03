#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: declaration_names_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-declaration-names.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "declaration name artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] && [ -x "$compiler" ] || exit 1
mkdir -p "$tmp/project/broken"
printf '@inc ./broken\nfn main() {}\n' > "$tmp/project/main.meh"
while IFS='|' read -r label message source; do
	printf '%b\nfn main() {}\n' "$source" > "$tmp/input.meh"
	printf '@mod broken\n%b\n' "$source" > "$tmp/project/broken/input.meh"
	for path in "$tmp/input.meh" "$tmp/project/main.meh"; do
		status=0
		"$timeout" -k 2 30 "$compiler" check "$path" --stdlib "$root/stdlib" > "$tmp/output" 2>&1 || status=$?
		[ "$status" -eq 1 ] && grep -Fq "$message" "$tmp/output" || {
			cat "$tmp/output" >&2; echo "$label: unexpected check status $status" >&2; exit 1
		}
	done
done <<'CASES'
struct|duplicate field 'value' in S|struct S { value:int64 value:int64 }
class-field|duplicate field 'value' in C|class C { value:int64 value:int64 }
union|duplicate field 'value' in U|union U { value:int64 value:int64 }
method|duplicate method 'F' in C|class C { fn F() {} fn F() {} }
interface|duplicate method 'F' in I|interface I { fn F()\nfn F() }
payload|duplicate payload field 'x' in V.Value|variant V { Value(x:int64, x:int64) }
parameter|duplicate parameter 'x' in f|fn f(x:int64, x:int64) {}
extern|duplicate parameter 'x' in f|extern fn f(x:int64, x:int64)
generic|duplicate type parameter 'T' in f|fn f[T, T](x:T) {}
method-parameter|duplicate parameter 'x' in F|class C { fn F(x:int64, x:int64) {} }
method-generic|duplicate type parameter 'T' in F|class C { fn F[T, T](x:T) {} }
interface-parameter|duplicate parameter 'x' in F|interface I { fn F(x:int64, x:int64) }
extension-parameter|duplicate parameter 'x' in F|class C {} extend class C { fn F(x:int64, x:int64) {} }
lambda|duplicate parameter 'x' in anonymous function|fn f() { callback = fn(x:int64, x:int64) {} }
discard-read|blank identifier '_' cannot be used as a value|fn f(_:int64) int64 { ret _ }
lambda-discard-read|blank identifier '_' cannot be used as a value|fn f() { callback = fn(_:int64) int64 { ret _ } }
CASES
cp "$root/tests/toolchain/fixtures/declaration_names/main.meh" "$tmp/control.meh"
printf 'declaration names ok\n' > "$tmp/expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" build "$tmp/control.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib $linker --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
	MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/$backend" > "$tmp/$backend.out" 2> "$tmp/$backend.err" || {
		cat "$tmp/$backend.out" "$tmp/$backend.err" >&2; exit 1
	}
	cmp "$tmp/expected" "$tmp/$backend.out"
	cmp "$tmp/leaks" "$tmp/$backend.err"
done
echo 'declaration names: root/import rejection and native/LLVM scope/discard controls pass with zero leaks'
