#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mehk_source_selection_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-source-selection.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export MEH_CACHE_DIR="$tmp/cache"
mkdir -p "$tmp/explicit/module" "$tmp/flat/nested" "$tmp/glob/parts/nested" "$tmp/glob/native"
cat > "$tmp/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	project = mehk.Project("example.com/source-selection")
	explicit = project.Binary("explicit-programme")
	explicit.Source("explicit/main.meh")
	explicit.Source("explicit/used.c")
	explicit.Source("./explicit/used.c")
	flat = project.Binary("flat-programme")
	flat.Source("flat")
	mehk.AddProject(project)
}
MEH
cat > "$tmp/explicit/main.meh" <<'MEH'
@mod app
@inc ./module
extern fn nativeValue() int64
fn main() { println(nativeValue() + module.Value()) }
MEH
printf '%s\n' '@mod module' 'fn Value() int64 { ret 22 }' > "$tmp/explicit/module/module.meh"
printf '%s\n' 'long long nativeValue(void) { return 20; }' > "$tmp/explicit/used.c"
printf '%s\n' 'int this file must not be compiled' > "$tmp/explicit/unused.c"
printf '%s\n' '@mod app' 'fn this file must not be analysed' > "$tmp/explicit/unused.meh"
cat > "$tmp/flat/main.meh" <<'MEH'
@mod flat
extern fn flatNative() int64
fn main() { println(flatNative() + FlatValue()) }
MEH
printf '%s\n' '@mod flat' 'fn FlatValue() int64 { ret 19 }' > "$tmp/flat/values.meh"
printf '%s\n' 'long long flatNative(void) { return 23; }' > "$tmp/flat/native.c"
printf '%s\n' 'int this file must not be compiled' > "$tmp/flat/nested/unused.c"
printf '%s\n' 'fn this file must not be analysed' > "$tmp/flat/nested/unused.meh"
cat > "$tmp/glob/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	project = mehk.Project("example.com/source-patterns")
	binary = project.Binary("pattern-programme")
	binary.Source("*.meh")
	binary.Source("moo*.meh")
	binary.Source("parts/*.meh", "native/*.c")
	paths = ["moo*.meh"]
	binary.Source("main.meh", paths...)
	mehk.AddProject(project)
}
MEH
cat > "$tmp/glob/main.meh" <<'MEH'
@mod app
extern fn foreignValue() int64
fn main() { println(Moo() + Part() + foreignValue()) }
MEH
printf '%s\n' '@mod app' 'fn Moo() int64 { ret 10 }' > "$tmp/glob/moo.meh"
printf '%s\n' '@mod app' 'fn Part() int64 { ret 13 }' > "$tmp/glob/parts/part.meh"
printf '%s\n' 'long long foreignValue(void) { return 19; }' > "$tmp/glob/native/part.c"
printf '%s\n' 'fn this file must not be analysed' > "$tmp/glob/parts/nested/unused.meh"
case $(uname -s) in
	OpenBSD) foreign_os=freebsd ;;
	*) foreign_os=openbsd ;;
esac
printf '%s\n' 'fn this target variant must not be analysed' > "$tmp/glob/parts/part_${foreign_os}.meh"
build() { "$compiler" build "$@" --stdlib "$stdlib" --static-runtime --static-stdlib; }
build "$tmp"
test "$("$tmp/explicit-programme")" = 42
test "$("$tmp/flat-programme")" = 42
build "$tmp/flat" -o "$tmp/plain-programme"
test "$("$tmp/plain-programme")" = 42
build "$tmp/glob"
test "$("$tmp/glob/pattern-programme")" = 42
sed 's@parts/\*.meh@missing/*.meh@' "$tmp/glob/mehkfile" > "$tmp/glob/unmatched"
mv "$tmp/glob/unmatched" "$tmp/glob/mehkfile"
if build "$tmp/glob" > "$tmp/unmatched.log" 2>&1; then
	echo 'unmatched source pattern unexpectedly succeeded' >&2
	exit 1
fi
grep -F 'source pattern matched no sources:' "$tmp/unmatched.log"
printf 'Declarative and plain builds selected their expected sources\n'
