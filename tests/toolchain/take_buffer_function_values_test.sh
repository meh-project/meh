#!/bin/sh
set -eu
compiler=${1:?usage: take_buffer_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_buffer_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_buffer_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-buffer-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

check_rejection()
{
	backend=$1
	mode=$2
	file=$3
	line=$4
	pattern=$5
	log="$tmp/$backend-$mode.log"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-$mode-cache" \
		"$timeout" -k 5 60 "$compiler" build "$file" -o "$tmp/$backend-$mode.o" \
		--stdlib "$stdlib" --force >"$log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$tmp/$backend-$mode.o" ] || ! grep -Fq "$file:$line:" "$log" || ! grep -Fq "$pattern" "$log"; then
		cat "$log" >&2
		echo "take_buffer_function_values_test: $backend accepted $mode ownership violation" >&2
		exit 1
	fi
}

cat > "$tmp/positive.meh" <<'MEH'
fn takeBufferCallback(value:take buffer)
{
	if value.len() != 1 { exit(80) }
	free(value)
}
fn borrowBufferCallback(value:borrow[buffer])
{
	if value.len() < 1 { exit(81) }
}
fn rebindBorrowedBuffer(value:borrow[buffer])
{
	value = new(buffer)
	value.appendByte(9)
	callback:fn (value:take buffer) = takeBufferCallback
	callback(value)
}
fn main() int64
{
	typedTake:fn (value:take buffer) = takeBufferCallback
	typed = new(buffer)
	typed.appendByte(42)
	typedTake(typed)
	inferredTake = takeBufferCallback
	inferred = new(buffer)
	inferred.appendByte(7)
	inferredTake(inferred)
	typedBorrow:fn (value:borrow[buffer]) = borrowBufferCallback
	borrowed = new(buffer)
	borrowed.appendByte(1)
	typedBorrow(borrowed)
	borrowed.appendByte(2)
	inferredBorrow = borrowBufferCallback
	inferredBorrow(borrowed)
	if borrowed.len() != 2 { exit(2) }
	free(borrowed)
	original = new(buffer)
	original.appendByte(3)
	rebindBorrowedBuffer(original)
	if original.len() != 1 { exit(3) }
	free(original)
	println("take buffer function-value regression ok")
	ret 0
}
MEH
printf 'take buffer function-value regression ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 90 "$compiler" build "$tmp/positive.meh" -o "$tmp/$backend.bin" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "take_buffer_function_values_test: $backend positive build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend.bin" >"$tmp/$backend.stdout" 2>"$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "take_buffer_function_values_test: $backend positive runtime/output failed (status $rc)" >&2
		exit 1
	fi

	for mode in callback-typed callback-inferred ordinary; do
		file="$tmp/$backend-$mode.meh"
		cat > "$file" <<'MEH'
fn consumeBuffer(value:take buffer) { free(value) }
fn main() int64
{
MEH
		case "$mode" in
			callback-typed) printf '\tcallback:fn (value:take buffer) = consumeBuffer\n\tsource = new(buffer)\n\tcallback(source)\n' >> "$file" ;;
			callback-inferred) printf '\tcallback = consumeBuffer\n\tsource = new(buffer)\n\tcallback(source)\n' >> "$file" ;;
			ordinary) printf '\tsource = new(buffer)\n\tconsumeBuffer(source)\n' >> "$file" ;;
		esac
		printf '\tsource.appendByte(7)\n\tret 0\n}\n' >> "$file"
		line=$(awk '/source\.appendByte/ { print NR; exit }' "$file")
		check_rejection "$backend" "$mode" "$file" "$line" 'moved'
	done

	for mode in callback-typed callback-inferred ordinary; do
		file="$tmp/$backend-borrowed-$mode.meh"
		cat > "$file" <<'MEH'
fn consumeBuffer(value:take buffer) { free(value) }
fn invalid(source:borrow[buffer])
{
MEH
		case "$mode" in
			callback-typed) printf '\tcallback:fn (value:take buffer) = consumeBuffer\n\tcallback(source)\n' >> "$file" ;;
			callback-inferred) printf '\tcallback = consumeBuffer\n\tcallback(source)\n' >> "$file" ;;
			ordinary) printf '\tconsumeBuffer(source)\n' >> "$file" ;;
		esac
		printf '}\nfn main() int64 { source = new(buffer); invalid(source); ret 0 }\n' >> "$file"
		line=$(awk '/callback\(source\)|consumeBuffer\(source\)/ { print NR; exit }' "$file")
		check_rejection "$backend" "borrowed-$mode" "$file" "$line" 'cannot transfer borrowed value'
	done
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	cmp "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout"
	cmp "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr"
fi
echo 'take_buffer_function_values_test: take/borrow callbacks, affine rebind and transfer diagnostics pass'
