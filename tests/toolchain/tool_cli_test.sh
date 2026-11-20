#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-tool-cli.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "tool_cli_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "compiler not found: $seed"

# The promoted Meh compiler defaults to native static linkage. C++ v0 callers
# pass MEH_TEST_RUNTIME_ARGS='' to use its embedded compatibility runtime.
runtime_args=${MEH_TEST_RUNTIME_ARGS---static-runtime --static-stdlib}
build_source()
{
	source=$1
	name=$2
	MEH_CACHE_DIR="$tmp/cache" "$seed" build $runtime_args --stdlib "$stdlib" "$source" \
		-o "$tmp/$name" --force >"$tmp/$name.build.out" 2>"$tmp/$name.build.err" \
		|| { cat "$tmp/$name.build.err" >&2; fail "could not build $name"; }
}

build_tool()
{
	build_source "$root/tools/$1" "$1"
}

build_tool countmeh
build_tool genindex
build_tool genroots
build_source "$root/tests/toolchain/syntaxqueries.meh" queries
"$tmp/queries" || fail "syntax queries failed"

"$tmp/countmeh" --help >"$tmp/count-help.out" 2>"$tmp/count-help.err" \
	|| fail "countmeh help failed"
grep -q 'count lines of Meh code' "$tmp/count-help.out" \
	|| fail "countmeh help missing description"
test ! -s "$tmp/count-help.err" || fail "countmeh help wrote stderr"

"$tmp/countmeh" "$root/tests/toolchain/fixture.meh" >"$tmp/count.out" 2>"$tmp/count.err" \
	|| fail "countmeh fixture failed"
grep -q '^Language' "$tmp/count.out" || fail "countmeh summary missing"
test ! -s "$tmp/count.err" || fail "countmeh summary wrote stderr"

mkdir -p "$tmp/count-tree/sub" "$tmp/count-linked"
printf '// comment\n\nx = 1\n' > "$tmp/count-tree/a.meh"
printf '/* comment\n */\n' > "$tmp/count-tree/sub/two words.meh"
printf 'x = 2\n' > "$tmp/count-linked/outside.meh"
ln -s "$tmp/count-linked" "$tmp/count-tree/directory-link"
ln -s "$tmp/count-tree" "$tmp/count-tree/sub/loop"
ln -s a.meh "$tmp/count-tree/file-link.meh"
mkfifo "$tmp/count-tree/special.meh"
limit=$(command -v gtimeout || command -v timeout)
(
	cd "$tmp"
	"$limit" 10 ./countmeh -f count-tree > count-files.out 2> count-files.err
) || fail "countmeh per-file fixture failed"
test ! -s "$tmp/count-files.err" || fail "countmeh per-file report wrote stderr"
awk '/^count-tree\// || /^SUM:/ { sub(/ +[0-9]+ +[0-9]+ +[0-9]+$/, " " $(NF-2) " " $(NF-1) " " $NF); print }' \
	"$tmp/count-files.out" > "$tmp/count-files.rows"
cat > "$tmp/count-files.expected" <<'EOF'
count-tree/a.meh 1 1 1
count-tree/file-link.meh 1 1 1
count-tree/sub/two words.meh 0 2 0
SUM: 2 4 2
EOF
cmp "$tmp/count-files.expected" "$tmp/count-files.rows" || fail "countmeh per-file rows or totals changed"
"$tmp/countmeh" "$tmp/count-tree/directory-link" > "$tmp/count-link.out" \
	|| fail "countmeh rejected an explicitly requested directory link"
grep -Eq '^Meh +1 +0 +0 +1$' "$tmp/count-link.out" || fail "countmeh explicit link totals changed"
if "$tmp/countmeh" "$tmp/count-tree" "$tmp/missing.meh" > "$tmp/count-missing.out" 2> "$tmp/count-missing.err"; then
	fail "countmeh accepted a missing path"
fi
grep -Fq 'missing.meh' "$tmp/count-missing.err" || fail "countmeh missing path diagnostic"

if "$tmp/countmeh" --unknown >"$tmp/count-bad.out" 2>"$tmp/count-bad.err"; then
	fail "countmeh accepted an unknown option"
fi
test ! -s "$tmp/count-bad.out" || fail "countmeh option error wrote stdout"
grep -q 'countmeh:' "$tmp/count-bad.err" || fail "countmeh option error missing"

MEH_STDLIB="$root/stdlib" MEH_INDEX_OUTPUT="$tmp/index.meh" \
	"$tmp/genindex" >"$tmp/index.out" 2>"$tmp/index.err" \
	|| { cat "$tmp/index.err" >&2; fail "genindex failed"; }
grep -q '^wrote ' "$tmp/index.out" || fail "genindex success message missing"
test ! -s "$tmp/index.err" || fail "genindex success wrote stderr"
grep -q 'RunMeasured' "$tmp/index.meh" || fail "intrinsic manifest row missing"
grep -q '^fn stdlibModule' "$tmp/index.meh" || fail "genindex output missing function"

# Source declarations win over fallback registrations. Disabled/global entries
# never become import suggestions, while new semantic module rows do.
cat > "$tmp/intrinsics.json" <<'JSON'
[
 {"name":"Contains","module":"wrong"},
 {"name":"ManifestOnly","module":"os"},
 {"name":"DisabledOnly","module":"os","semantic":false},
 {"name":"GlobalOnly","module":""}
]
JSON
MEH_STDLIB="$root/stdlib" MEH_INTRINSICS="$tmp/intrinsics.json" MEH_INDEX_OUTPUT="$tmp/index-check.meh" \
 "$tmp/genindex" >"$tmp/manifest.out" 2>"$tmp/manifest.err" || fail "manifest fixture generation failed"
cat >> "$tmp/index-check.meh" <<'MEH'
fn main()
{
 if stdlibModule("Contains") != "strings" { exit(1) }
 if stdlibModule("ManifestOnly") != "os" { exit(2) }
 if stdlibModule("DisabledOnly") != "" or stdlibModule("GlobalOnly") != "" { exit(3) }
}
MEH
build_source "$tmp/index-check.meh" index-check
"$tmp/index-check" || fail "manifest filtering or source precedence failed"

if MEH_STDLIB="$root/stdlib" MEH_INDEX_OUTPUT="$tmp/missing/index.meh" \
	"$tmp/genindex" >"$tmp/index-bad.out" 2>"$tmp/index-bad.err"; then
	fail "genindex succeeded after a write failure"
fi
test ! -s "$tmp/index-bad.out" || fail "genindex write failure reported success"
test -s "$tmp/index-bad.err" || fail "genindex write failure missing diagnostic"

printf '%s\n' '-----BEGIN CERTIFICATE-----' 'test' '-----END CERTIFICATE-----' >"$tmp/bundle.pem"
"$tmp/genroots" "$tmp/bundle.pem" "$tmp/roots.meh" Test RootBundle >"$tmp/roots.out" 2>"$tmp/roots.err" \
	|| fail "genroots failed"
test ! -s "$tmp/roots.out" || fail "genroots success wrote stdout"
test ! -s "$tmp/roots.err" || fail "genroots success wrote stderr"
grep -q '^const RootBundle:string' "$tmp/roots.meh" || fail "genroots output missing constant"

if "$tmp/genroots" >"$tmp/roots-bad.out" 2>"$tmp/roots-bad.err"; then
	fail "genroots accepted missing arguments"
fi
test ! -s "$tmp/roots-bad.out" || fail "genroots usage wrote stdout"
grep -q '^usage: genroots' "$tmp/roots-bad.err" || fail "genroots usage missing"

echo "tool CLI: ok"
