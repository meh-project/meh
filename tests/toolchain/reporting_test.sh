#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${1:-${MEH:-$ROOT/mehc/mehc}}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-reporting.XXXXXX")
TMP=$(CDPATH= cd -- "$TMP" && pwd -P)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$TMP"; else echo "Reporting artefacts: $TMP" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "reporting_test: $*" >&2
	exit 1
}

mkdir -p "$TMP/project"
cat > "$TMP/project/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/reporting")
	b = p.Binary("reporting")
	b.Source("main.meh")
	b.Optimisation("debug", "debug")
	mehk.AddProject(p)
}
EOF
cat > "$TMP/project/main.meh" <<'EOF'
fn main()
{
}
EOF

export MEH_CACHE_DIR="$TMP/cache"
# Keep this regression independent of the user's installed shared providers.
meh() { "$MEH" "$@" --stdlib "$ROOT/stdlib" --static-runtime --static-stdlib; }

first=$(meh build "$TMP/project" --force 2>&1) || fail "first build failed: $first"
echo "$first" | grep -q "BUILD .*: compiling" || fail "missing compile progress"
echo "$first" | grep -q "BUILD $TMP/project/reporting: linked" || fail "missing link progress"
[ "$(echo "$first" | grep -Fc "BUILD $TMP/project/reporting: linked")" = 1 ] || fail "duplicate link progress"
echo "$first" | grep -q "BUILD SUCCEEDED: $TMP/project" || fail "missing build success"
if echo "$first" | grep -q "meh-mehk-"; then
	fail "temporary mehkfile path leaked"
fi

debug=$(meh build "$TMP/project" --profile=debug --debug-info -o "$TMP/project/reporting-debug" --force --verbose 2>&1) || fail "debug build failed: $debug"
# Native optimisation runs internally; LLVM exposes its policy in tool arguments.
if [ "${MEH_BACKEND:-}" = llvm ]; then
	echo "$debug" | grep -q -- "-O0" || fail "debug profile did not select the debug optimisation policy"
fi
test -x "$TMP/project/reporting-debug" || fail "debug build output missing"
test -d "$TMP/project/reporting-debug.dSYM" || fail "debug companion missing"
rm "$TMP/project/reporting-debug"
debug_again=$(meh build "$TMP/project" --profile=debug --debug-info -o "$TMP/project/reporting-debug" 2>&1) || fail "repeat debug build failed: $debug_again"
echo "$debug_again" | grep -q "BUILD $TMP/project/reporting-debug: linked" || fail "debug companion build was cached"

# Generated cache and staging trees are not project source inputs.
mkdir -p "$TMP/project/build/dist/stage"
printf 'fn generated() {}\n' > "$TMP/project/build/dist/stage/generated.meh"
rm "$TMP/project/reporting"
cached=$(meh build "$TMP/project" 2>&1) || fail "cached build failed: $cached"
echo "$cached" | grep -q "up to date (cached)" || fail "missing cache report"
test -x "$TMP/project/reporting" || fail "cached build did not restore output"
if echo "$cached" | grep -q ': linked'; then fail "cached build reported linking"; fi
echo "$cached" | grep -q "BUILD SUCCEEDED: $TMP/project" || fail "missing cached success"

quiet=$(meh build --quiet "$TMP/project" 2>&1) || fail "quiet build failed: $quiet"
test -z "$quiet" || fail "quiet build produced output: $quiet"

printf '\n// changed input\n' >> "$TMP/project/main.meh"
changed=$(meh build "$TMP/project" 2>&1) || fail "changed build failed: $changed"
echo "$changed" | grep -q "BUILD $TMP/project/reporting: linked" || fail "changed input was not rebuilt"
if echo "$changed" | grep -q "BUILD $TMP/project/reporting: up to date"; then fail "stale cache accepted"; fi

if failed=$(meh build "$TMP/project" --force -o "$TMP/missing/reporting" 2>&1); then fail "failed publication succeeded"; fi
if echo "$failed" | grep -Eq ': linked|BUILD SUCCEEDED'; then fail "failed publication reported success: $failed"; fi
echo "$failed" | grep -q 'BUILD FAILED' || fail "missing publication failure summary"

prefix="$TMP/prefix"
installed=$(meh install --prefix "$prefix" "$TMP/project" 2>&1) || fail "install failed: $installed"
echo "$installed" | grep -q "INSTALL $TMP/project: prefix $prefix" || fail "missing install prefix"
echo "$installed" | grep -q "INSTALL file: $TMP/project/reporting -> $prefix/bin/reporting" || fail "missing install destination"
echo "$installed" | grep -q "INSTALL SUCCEEDED: $TMP/project" || fail "missing install success"
test -x "$prefix/bin/reporting" || fail "installed binary missing"

count=$(echo "$installed" | grep -Fc "INSTALL file: $TMP/project/reporting -> $prefix/bin/reporting")
[ "$count" = 1 ] || fail "binary reported more than once"
if echo "$installed" | grep -Eq 'meh-install(-stage)?-'; then fail "installation staging path leaked"; fi
quiet=$(meh install --quiet --prefix "$prefix" "$TMP/project" 2>&1) || fail "quiet install failed: $quiet"
test -z "$quiet" || fail "quiet install produced output: $quiet"

if meh build "$TMP/project/missing.meh" 2>&1; then
	fail "missing source unexpectedly built"
fi
failed=$(meh build "$TMP/project/missing.meh" 2>&1 || true)
echo "$failed" | grep -q "BUILD FAILED: $TMP/project/missing.meh" || fail "missing failure summary"

echo "reporting_test: ok"
