#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
stdlib=${2:-$root/stdlib}
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-tool-stream.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Tool stream artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)

fail()
{
	echo "tool_stream_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

build_tool()
{
	name=$1
	MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 120 \
		"$compiler" build "$root/tools/$name" --stdlib "$stdlib" \
			--static-runtime --static-stdlib --linker mld -o "$tmp/$name" >"$tmp/$name.build.out" 2>"$tmp/$name.build.err" \
		|| { cat "$tmp/$name.build.err" >&2; fail "could not build $name"; }
}

assert_error_streams()
{
	name=$1
	shift
	if "$tmp/$name" "$@" >"$tmp/$name.out" 2>"$tmp/$name.err"; then
		fail "$name unexpectedly succeeded"
	fi
	test ! -s "$tmp/$name.out" || fail "$name wrote an error to stdout"
	test -s "$tmp/$name.err" || fail "$name did not report an error on stderr"
}

build_tool mehshape

cat > "$tmp/duplicate-inc.meh" <<'EOF'
@inc strings
@inc strings
fn main() {}
EOF
if "$tmp/mehshape" -l "$tmp/duplicate-inc.meh" >"$tmp/duplicate-inc.out" 2>"$tmp/duplicate-inc.err"; then
	fail "mehshape did not flag duplicate @inc"
fi
grep -Fq "$tmp/duplicate-inc.meh:2:1: error: duplicate @inc 'strings'" "$tmp/duplicate-inc.err" || fail "mehshape duplicate @inc diagnostic lacks source location"

cat > "$tmp/unused-inc.meh" <<'EOF'
@inc os
fn main() {}
EOF
if "$tmp/mehshape" -l "$tmp/unused-inc.meh" >"$tmp/unused-inc.out" 2>"$tmp/unused-inc.err"; then
	fail "mehshape did not flag an unused @inc"
fi
grep -Fq "$tmp/unused-inc.meh:1:1: warning: @inc 'os' is unused in this file" "$tmp/unused-inc.err" || fail "mehshape unused @inc diagnostic lacks source location"

cat > "$tmp/used-inc.meh" <<'EOF'
@inc os
fn main()
{
	_ = os.Cwd()
}
EOF
"$tmp/mehshape" -l -F "$tmp/used-inc.meh" >"$tmp/used-inc.out" 2>"$tmp/used-inc.err" || :
if grep -Fq "@inc 'os' is unused" "$tmp/used-inc.err"; then
	fail "mehshape reported a qualified @inc use as unused"
fi

assert_error_streams mehshape "$tmp/missing.meh"

"$tmp/mehshape" -p "$root/tests/syntax/braces.meh" > "$tmp/braces.meh"
grep -Fq 'println("received {} and {}", a, b)' "$tmp/braces.meh" || fail 'format placeholders changed'
grep -Fq 'println("progress {red}100%{reset}")' "$tmp/braces.meh" || fail 'colour tokens changed'
"$tmp/mehshape" -p "$tmp/braces.meh" > "$tmp/braces-again.meh"
cmp "$tmp/braces.meh" "$tmp/braces-again.meh" || fail 'formatting is not idempotent'
"$tmp/mehshape" -p -P "$root/tests/syntax/paranoid.meh" > "$tmp/paranoid.meh"
grep -Fq '_ = fetch()' "$tmp/paranoid.meh" || fail 'discarded result was not rewritten'
grep -Fq 'co fetch()' "$tmp/paranoid.meh" || fail 'coroutine spawn changed'
if grep -Eq '_ = (log|println)\(' "$tmp/paranoid.meh"; then fail 'void call was rewritten'; fi


# Every repaired file must pass the semantic checker and be stable on repetition.
check_imports()
{
 file=$1
 "$tmp/mehshape" "$file" || fail "import rewrite failed: $file"
 "$compiler" check --stdlib "$stdlib" "$file" >"$tmp/import-check.log" 2>&1 \
  || { cat "$tmp/import-check.log" >&2; fail "rewritten source failed checking"; }
 cp "$file" "$tmp/before.meh"
 "$tmp/mehshape" "$file" || fail "repeat rewrite failed"
 cmp "$file" "$tmp/before.meh" || fail "import rewrite is not idempotent"
}
cat > "$tmp/bare.meh" <<'MEH'
fn main() { _ = Contains("abc", "a") }
MEH
check_imports "$tmp/bare.meh"
grep -q '^@dot strings$' "$tmp/bare.meh" || fail "bare call needs a dot import"
cat > "$tmp/qualified.meh" <<'MEH'
@inc strings
fn main() { _ = strings.Contains("abc", "a"); _ = Contains("abc", "b") }
MEH
check_imports "$tmp/qualified.meh"
grep -q '^@inc strings$' "$tmp/qualified.meh" || fail "qualified import was lost"
grep -q '^@dot strings$' "$tmp/qualified.meh" || fail "qualified import hid bare use"
cat > "$tmp/dot.meh" <<'MEH'
@dot strings
fn main() { _ = Contains("abc", "a") }
MEH
check_imports "$tmp/dot.meh"
[ "$(grep -c '^@dot strings$' "$tmp/dot.meh")" = 1 ] || fail "existing dot import repeated"
cat > "$tmp/transitive.meh" <<'MEH'
@inc os
fn main() { _ = os.Pid(); _ = Contains("abc", "a") }
MEH
check_imports "$tmp/transitive.meh"
grep -q '^@dot strings$' "$tmp/transitive.meh" || fail "transitive dependency hid bare use"
cat > "$tmp/shadow.meh" <<'MEH'
fn invoke(Contains:fn(string, string) bool) bool { ret Contains("abc", "a") }
fn main() { Contains = fn(a:string, b:string) bool { ret a == b }; _ = invoke(Contains) }
MEH
check_imports "$tmp/shadow.meh"
if grep -q '^@dot ' "$tmp/shadow.meh"; then fail "local shadow gained an import"; fi
mkdir "$tmp/siblings"
cat > "$tmp/siblings/main.meh" <<'MEH'
@mod sample
fn main() { _ = Contains("abc", "a") }
MEH
cat > "$tmp/siblings/helper.meh" <<'MEH'
@mod sample
fn Contains(a:string, b:string) bool { ret a == b }
MEH
check_imports "$tmp/siblings/main.meh"
if grep -q '^@dot ' "$tmp/siblings/main.meh"; then fail "sibling declaration gained an import"; fi

echo "tool_stream_test: ok"
