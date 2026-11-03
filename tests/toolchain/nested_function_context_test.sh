#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard-library path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-nested-context.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=$(command -v timeout || command -v gtimeout)
cat > "$tmp/main.meh" <<'EOF'
fn identity[T](value:T) T { values = [value]; ret values[0] }
fn number() int64 { ret 7 }
fn borrowed(values:borrow[[]int64]) borrow(values) []int64
{
	callback = fn () int64 { values = [7]; ret values[0] }
	if callback() != 7 { exit(1) }
	reference = number
	if identity(reference()) != 7 { exit(2) }
	ret values
}
@unsafe
fn main()
{
	callback = fn () int64 { ret 7 }
	_ = callback()
	pointer = rawAlloc(uint64(8))
	rawStore64(pointer, 0, 7)
	value = identity(int64(7))
	if rawLoad64(pointer, 0) != value { exit(3) }
	reference = number
	if rawLoad64(pointer, 0) != reference() { exit(4) }
	rawFree(pointer)
	values = [7]
	if borrowed(values)[0] != 7 { exit(5) }
	println("nested function context ok")
}
EOF
cat > "$tmp/rejected.meh" <<'EOF'
@unsafe
fn main()
{
	callback = fn () uint64 { ret rawAlloc(uint64(8)) }
	_ = callback()
}
EOF
cat > "$tmp/break.meh" <<'EOF'
fn main()
{
	for true
	{
		callback = fn () int64 { break; ret 7 }
		_ = callback()
		break
	}
}
EOF
printf 'nested function context ok\n' > "$tmp/expected"
for backend in llvm darwin-arm64
do
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 60 "$compiler" build "$tmp/main.meh" -o "$tmp/$backend" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/$backend.log" 2>&1 || {
		cat "$tmp/$backend.log" >&2; exit 1
	}
	"$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr" || {
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; exit 1
	}
	cmp "$tmp/expected" "$tmp/$backend.stdout"
	test ! -s "$tmp/$backend.stderr"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 60 "$compiler" build "$tmp/rejected.meh" -o "$tmp/rejected-$backend" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/rejected-$backend.log" 2>&1
	rc=$?
	set -e
	test "$rc" -eq 1 && test ! -e "$tmp/rejected-$backend" && \
		grep -Fq 'raw memory operations require an unsafe function' "$tmp/rejected-$backend.log" && \
		grep -Fq "$tmp/rejected.meh:4" "$tmp/rejected-$backend.log" || {
		cat "$tmp/rejected-$backend.log" >&2; exit 1
	}
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 60 "$compiler" build "$tmp/break.meh" -o "$tmp/break-$backend" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/break-$backend.log" 2>&1
	rc=$?
	set -e
	test "$rc" -eq 1 && test ! -e "$tmp/break-$backend" && \
		grep -Fq 'break outside a loop' "$tmp/break-$backend.log" && \
		grep -Fq "$tmp/break.meh:5" "$tmp/break-$backend.log" || {
		cat "$tmp/break-$backend.log" >&2; exit 1
	}
done
cmp "$tmp/llvm.stdout" "$tmp/darwin-arm64.stdout"
cmp "$tmp/llvm.stderr" "$tmp/darwin-arm64.stderr"
echo 'nested_function_context_test: ok'
