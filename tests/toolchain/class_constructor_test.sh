#!/bin/sh
set -eu

compiler=${1:?compiler path required}
stdlib=${2:?stdlib path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-class-constructor.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=${MEH_TIMEOUT:-gtimeout}

# Exercise the actual lookup helper with a small registry, without loading
# the complete compiler into each unit programme.
mkdir "$tmp/lookup"
cp "$root/tests/toolchain/fixtures/arm64_class_lookup_unit.meh" "$tmp/lookup/main.meh"
{
	printf '@mod mehc\n@dot strings\n'
	awk '/^fn arm64ClassInfo\(/ { copying=1 } copying { print } copying && /^}/ { exit }' "$root/mehc/arm64_backend.meh"
	for declaration in 'enum TK' 'class SType'; do
		awk -v start="$declaration" '$0==start { copying=1 } copying { print } copying && /^}/ { exit }' "$root/mehc/compiler/a_types.meh"
	done
	for name in arm64TypeName arm64TypeKey arm64QualifiedNameSuffix arm64DeclaredType; do
		awk -v start="fn $name(" 'index($0,start)==1 { copying=1 } copying { print } copying && /^}/ { exit }' "$root/mehc/arm64_backend.meh"
	done
	sed '/^@mod /d; /^@dot /d' "$root/mehc/arm64_declared_names.meh"
} > "$tmp/lookup/helper.meh"
for backend in '' llvm; do
	MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/lookup-cache" "$timeout" -k 5 180 "$compiler" build \
		"$tmp/lookup" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		-o "$tmp/lookup-unit" --force >"$tmp/lookup.log" 2>&1 || { cat "$tmp/lookup.log" >&2; exit 1; }
	MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/lookup-unit" >"$tmp/lookup.stdout" 2>"$tmp/lookup.stderr"
	printf 'class lookup oracle passed\n' >"$tmp/lookup.expected"
	cmp "$tmp/lookup.expected" "$tmp/lookup.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' >"$tmp/lookup.expected"
	cmp "$tmp/lookup.expected" "$tmp/lookup.stderr"
done

build_run()
{
	label=$1
	source=$2
	MEH_CACHE_DIR="$tmp/$label-cache" "$timeout" -k 5 60 "$compiler" build \
		"$source" --stdlib "$stdlib" -o "$tmp/$label" --force >"$tmp/build.log" 2>&1 || {
		cat "$tmp/build.log" >&2
		exit 1
	}
	"$timeout" -k 5 10 "$tmp/$label" >"$tmp/stdout" 2>"$tmp/stderr" || {
		cat "$tmp/stdout" "$tmp/stderr" >&2
		exit 1
	}
	cmp "$tmp/expected" "$tmp/stdout"
	[ ! -s "$tmp/stderr" ]
}

# Plain struct fields are currently supported by the LLVM backend.
printf '%s\n' 'before method' 'matches: false' 'after method' >"$tmp/expected"
MEH_BACKEND=llvm build_run identity "$root/tests/lang/class_identity.meh"

mkdir -p "$tmp/project/local"
touch "$tmp/project/mehkfile"
cat >"$tmp/project/local/local.meh" <<'EOF'
@mod local
class Application
{
	value:int64
	fn init(value:int64) error
	{
		self.value = value
		if value < 0 { ret error("constructor failed") }
		ret nil
	}
	fn Read() int64 { ret self.value }
}
EOF
cat >"$tmp/project/main.meh" <<'EOF'
@inc local
fn main() int64
{
	app,e = new local.Application(42)
	if e != nil or app.Read() != 42 { ret 1 }
	failed,problem = new local.Application(-1)
	if problem == nil or problem.str() != "constructor failed" { ret 2 }
	if failed.Read() != -1 { ret 3 }
	println("qualified constructors ok")
	ret 0
}
EOF
printf '%s\n' 'qualified constructors ok' >"$tmp/expected"
MEH_BACKEND=llvm build_run qualified "$tmp/project/main.meh"

# Keep the existing flat import form covered too.
sed -e 's/@inc local/@dot local/' -e 's/new local.Application/new Application/g' \
	"$tmp/project/main.meh" >"$tmp/project/flat.meh"
MEH_BACKEND=llvm build_run flat "$tmp/project/flat.meh"

if [ "$(uname -s)/$(uname -m)" = Darwin/arm64 ]; then
	MEH_BACKEND= build_run direct-qualified "$tmp/project/main.meh"
	MEH_BACKEND= build_run direct-flat "$tmp/project/flat.meh"
fi
echo "class_constructor_test: ok"
