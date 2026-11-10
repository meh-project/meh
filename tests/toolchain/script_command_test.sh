#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-script-command.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "script_command_test: $*" >&2
	exit 1
}

meh=${MEH_COMPILER:-}
if [ -z "$meh" ]; then
	[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
	meh="$tmp/stage2"
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/cache" "$seed" build "$root/mehc" --stdlib "$root/stdlib" -o "$meh" --force \
			>/dev/null 2>"$tmp/stage2.log" || {
			cat "$tmp/stage2.log" >&2
			fail "could not build a fresh stage2 compiler"
		}
fi
[ -x "$meh" ] || fail "stage2 compiler not found: $meh"

cat > "$tmp/script.meh" <<'EOF'
println("Meh")
EOF

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/run-cache" "$meh" script "$tmp/script.meh" >"$tmp/output" 2>"$tmp/error" || {
	cat "$tmp/error" >&2
	fail "public script command failed"
}
printf 'Meh\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/output" || fail "public script command output differs"

cat > "$tmp/qualified-regex.meh" <<'MEH'
@inc strings
fn main()
{
 for pattern = ["a+", "("]
 {
  matched, matchError = strings.Match(pattern, "aaa")
  found, findError = strings.Find(pattern, "aaa")
  if pattern == "(" { if matchError == nil or findError == nil { exit(1) } }
  else { if !matched or found != "aaa" or matchError != nil or findError != nil { exit(2) } }
 }
 matcher = strings.Match
 matched, problem = matcher("a+", "aaa")
 if !matched or problem != nil { exit(3) }
 println("qualified regex ok")
}
MEH
"$meh" script "$tmp/qualified-regex.meh" > "$tmp/regex-output" 2> "$tmp/regex-error" || {
 cat "$tmp/regex-error" >&2
 fail "qualified regular expressions failed"
}
grep -Fxq 'qualified regex ok' "$tmp/regex-output" || fail "qualified regular expression output differs"

cat > "$tmp/facade.meh" <<'EOF'
@inc os
fn main()
{
	lookup = os.Envstr
	println("facade {} {}", os.Envstr("MEH_SCRIPT_FACADE_TEST", "missing"), lookup("MEH_SCRIPT_FACADE_TEST", "missing"))
}
EOF
MEH_SCRIPT_FACADE_TEST=host "$meh" script "$tmp/facade.meh" > "$tmp/facade-output" 2> "$tmp/facade-error" || {
	cat "$tmp/facade-error" >&2
	fail "direct or function-value host dispatch failed"
}
printf 'facade host host\n' > "$tmp/facade-expected"
cmp "$tmp/facade-expected" "$tmp/facade-output" || fail "host dispatch output differs"

cat > "$tmp/arguments.meh" <<'EOF'
@inc os

defer println("defer first")
defer println("defer second")
println("argv {} {}", argv[0], argv[1])
println("progname {}", os.Progname())
exit(7)
EOF

if  MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/args-cache" "$meh" script "$tmp/arguments.meh" alpha beta >"$tmp/args-output" 2>"$tmp/args-error"; then
	fail "script exit did not reach the command status"
else
	rc=$?
	[ "$rc" -eq 7 ] || fail "script exit returned $rc instead of 7"
fi
{
	printf 'argv alpha beta\n'
	printf 'progname %s\n' "$tmp/arguments.meh"
	printf 'defer second\n'
	printf 'defer first\n'
} > "$tmp/args-expected"
cmp "$tmp/args-expected" "$tmp/args-output" || fail "script arguments, progname or defers differ"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	"$meh" script "$root/examples/basics/variadic.meh" >"$tmp/variadic-output" 2>"$tmp/variadic-error" || {
	cat "$tmp/variadic-error" >&2
	fail "public script command could not run a variadic top-level script"
}
cat > "$tmp/variadic-expected" <<'EOF'
Sum() = 0
Sum(1, 2, 3) = 6
colours: red green blue
Sum(nums...) = 9
EOF
cmp "$tmp/variadic-expected" "$tmp/variadic-output" || fail "variadic script output differs"

for example in \
	examples/basics/argv.meh \
	examples/basics/enums.meh \
	examples/basics/floats.meh \
	examples/basics/formatting.meh \
	examples/basics/logic.meh \
	examples/basics/loops.meh \
	examples/basics/strings.meh \
	examples/basics/system.meh \
	examples/types/bitwise.meh
do
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		"$meh" script "$root/$example" >"$tmp/example-output" 2>"$tmp/example-error" || {
		cat "$tmp/example-error" >&2
		fail "public script command could not run $example"
	}
done

cat > "$tmp/blocked.meh" <<'EOF'
@inc net
fn main() { net.DialUDP("127.0.0.1", 1, 1) }
EOF
cat > "$tmp/blocked-value.meh" <<'EOF'
@inc net
fn main()
{
	dial = net.DialUDP
	dial("127.0.0.1", 1, 1)
}
EOF
for form in blocked blocked-value; do
	if "$meh" script "$tmp/$form.meh" > "$tmp/$form-output" 2> "$tmp/$form-error"; then
		fail "$form accepted an unavailable host operation"
	fi
	grep -Eq 'unavailable in the trusted script host|unavailable in script mode' "$tmp/$form-error" || {
		cat "$tmp/$form-error" >&2
		fail "$form did not preserve host rejection"
	}
done

echo "script_command_test: ok"
