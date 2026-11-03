#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard-library path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-literal-pool.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=$(command -v timeout || command -v gtimeout)
# The decoder has no hexadecimal escape. Write actual NUL bytes inside literals.
cat > "$tmp/main.meh" <<'EOF'
mut EmptyLiteral:string
mut UnicodeLiteral:string = "Blåbær 🍓"
fn main()
{
EOF
printf '\tfirst = error("a\000b")\n\tsecond = error("a\000b")\n' >> "$tmp/main.meh"
cat >> "$tmp/main.meh" <<'EOF'
	short = error("a")
	if first != second or first == short { exit(1) }
	bytes = strbytes(first.str())
	if len(bytes) != 3 or bytes[1] != 0 { exit(2) }
	values = map[error]int64{first:1, second:2, short:3}
	if len(values) != 2 or values[first] != 2 { exit(3) }
	if EmptyLiteral != "" or len(strbytes(EmptyLiteral)) != 0 { exit(4) }
	unicode = strbytes(UnicodeLiteral)
	if len(unicode) != 13 or unicode[2] != byte(195) or unicode[3] != byte(165) or unicode[9] != byte(240) { exit(5) }
	println("Blåbær 🍓")
	println("literal bytes ok")
}
EOF
printf 'Blåbær 🍓\nliteral bytes ok\n' > "$tmp/expected"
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
done
echo 'darwin_arm64_literal_pool_test: ok'
