#!/bin/sh
set -eu

compiler=${1:?usage: borrow_transfer_test.sh COMPILER STDLIB}
stdlib=${2:?usage: borrow_transfer_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'borrow_transfer_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-borrow-transfer.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$tmp/move.meh" <<'EOF'
class BorrowTransferClass { value:int64 }
fn invalid(value:borrow[BorrowTransferClass]) BorrowTransferClass
{
	ret move(value)
}
fn main() int64 { ret 0 }
EOF
cat > "$tmp/take.meh" <<'EOF'
class BorrowTransferClass { value:int64 }
fn invalid(value:borrow[BorrowTransferClass]) BorrowTransferClass
{
	ret take(value)
}
fn main() int64 { ret 0 }
EOF
cat > "$tmp/direct-call.meh" <<'EOF'
class BorrowTransferClass { value:int64 }
fn consume(value:take BorrowTransferClass) { }
fn invalid(value:borrow[BorrowTransferClass])
{
	consume(value)
}
fn main() int64 { ret 0 }
EOF
cat > "$tmp/callback.meh" <<'EOF'
struct BorrowTransferRecord { value:int64 }
fn consume(value:take BorrowTransferRecord) { }
fn invalid(value:borrow[BorrowTransferRecord])
{
	callback = consume
	callback(value)
}
fn main() int64 { ret 0 }
EOF
cat > "$tmp/class-callback.meh" <<'EOF'
class BorrowTransferClass { value:int64 }
fn consume(value:take BorrowTransferClass) { }
fn invalid(value:borrow[BorrowTransferClass])
{
	callback = consume
	callback(value)
}
fn main() int64 { ret 0 }
EOF
cat > "$tmp/positive.meh" <<'EOF'
class BorrowTransferClass { value:int64 }
fn replace(value:borrow[BorrowTransferClass]) BorrowTransferClass
{
	value = new BorrowTransferClass
	ret move(value)
}
fn scalar(value:int64) int64 { ret move(value) }
fn main() int64
{
	if scalar(7) != 7 { exit(1) }
	if replace(new BorrowTransferClass) == nil { exit(2) }
	ret 0
}
EOF

for backend in $backends; do
	for case_name in move take direct-call callback class-callback; do
		if MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$case_name" \
			"$timeout" -k 5 90 "$compiler" build "$tmp/$case_name.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
			-o "$tmp/$backend-$case_name" > "$tmp/$backend-$case_name.log" 2>&1; then
			cat "$tmp/$backend-$case_name.log" >&2
			echo "borrow_transfer_test: $backend accepted borrowed transfer in $case_name" >&2
			exit 1
		fi
		if ! grep -Fq 'cannot transfer borrowed value' "$tmp/$backend-$case_name.log" ||
			! grep -Fq "$tmp/$case_name.meh:" "$tmp/$backend-$case_name.log" ||
			[ -e "$tmp/$backend-$case_name" ]; then
			cat "$tmp/$backend-$case_name.log" >&2
			echo "borrow_transfer_test: $backend did not report a source-labelled borrowed transfer in $case_name" >&2
			exit 1
		fi
	done
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-positive" \
		"$timeout" -k 5 90 "$compiler" build "$tmp/positive.meh" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		-o "$tmp/$backend-positive" > "$tmp/$backend-positive.build.log" 2>&1; then
		cat "$tmp/$backend-positive.build.log" >&2
		echo "borrow_transfer_test: $backend rejected legal scalar move or reassigned borrow" >&2
		exit 1
	fi
	if ! "$timeout" -k 2 10 "$tmp/$backend-positive" > "$tmp/$backend-positive.stdout" 2> "$tmp/$backend-positive.stderr"; then
		cat "$tmp/$backend-positive.stdout" "$tmp/$backend-positive.stderr" >&2
		echo "borrow_transfer_test: $backend positive control failed at runtime" >&2
		exit 1
	fi
	[ ! -s "$tmp/$backend-positive.stdout" ] && [ ! -s "$tmp/$backend-positive.stderr" ] || {
		cat "$tmp/$backend-positive.stdout" "$tmp/$backend-positive.stderr" >&2
		echo "borrow_transfer_test: $backend positive control changed output" >&2
		exit 1
	}
done

echo 'borrow_transfer_test: borrowed transfers rejected; scalar move and reassigned borrow pass'
