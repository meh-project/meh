#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: shared_stdlib_namespace_test.sh COMPILER}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0;; esac
work=$(mktemp -d /tmp/meh-shared-namespace.XXXXXX)
work=$(CDPATH= cd -- "$work" && pwd -P)
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Shared namespace artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$work/stdlib/aformatter" "$work/stdlib/other" "$work/source/mehc" "$work/output"
for module in runtime os io strings mehk ansi gzip deflate huffman checksum; do ln -s "$root/stdlib/$module" "$work/stdlib/$module"; done
ln -s "$work/stdlib" "$work/source/stdlib"
cat > "$work/stdlib/aformatter/main.meh" <<'MEH'
@mod aformatter
class Object { value:int64; fn init(value:int64) { self.value = value } }
fn Format(value:int64) int64 { o = new Object(value); ret o.value + 3 }
MEH
cat > "$work/stdlib/other/main.meh" <<'MEH'
@mod other
class Object { left:int64; right:int64; fn init(a:int64,b:int64) { self.left = a; self.right = b } }
fn Sum(a:int64,b:int64) int64 { o = new Object(a,b); ret o.left + o.right }
MEH
cat > "$work/source/mehc/mehkfile" <<'MEH'
@inc mehk
fn targets() { p = mehk.Project("example.com/shared-namespace"); b = p.Binary("mehc"); b.Source("."); mehk.AddProject(p) }
MEH
cat > "$work/source/mehc/main.meh" <<'MEH'
@inc aformatter
@inc other
fn main() { println(aformatter.Format(39) + other.Sum(1,2)) }
MEH
limit=$(command -v gtimeout || command -v timeout)
for backend in ${MEH_SHARED_NAMESPACE_BACKENDS:-native llvm}; do
	selection=; [ "$backend" != llvm ] || selection=llvm
	export MEH_CACHE_DIR="$work/cache-$backend"
	build() { if ! MEH_BACKEND="$selection" "$limit" -k 5 120 "$compiler" build "$work/source/mehc/" --stdlib "$work/stdlib" --workers=4 --force -o "$work/output/mehc" > "$work/$backend-$1.log" 2>&1; then cat "$work/$backend-$1.log" >&2; exit 1; fi; }
	build cold
	[ "$("$limit" -k 2 15 "$work/output/mehc")" = 45 ]
	"$compiler" cache clear "$work/source/mehc" > "$work/$backend-clear.log" 2>&1
	build refreshed
	grep -Fq 'libmeh_runtime.dylib: compiling' "$work/$backend-refreshed.log"
	grep -Fq 'libmeh_std.dylib: compiling' "$work/$backend-refreshed.log"
	[ "$("$limit" -k 2 15 "$work/output/mehc")" = 45 ]
done
printf 'Shared stdlib preserves colliding type and intrinsic names and rebuilds providers after cache clear\n'
