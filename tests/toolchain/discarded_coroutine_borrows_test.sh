#!/bin/sh
set -eu

compiler=${1:?usage: discarded_coroutine_borrows_test.sh COMPILER STDLIB}
stdlib=${2:?usage: discarded_coroutine_borrows_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'discarded_coroutine_borrows_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/discarded_coroutine_borrows"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-discarded-coroutine-borrows.XXXXXX")
cleanup()
{
	rc=$?
	trap - EXIT
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"; else
		echo "discarded_coroutine_borrows_test: logs preserved in $tmp" >&2
	fi
	exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "discarded_coroutine_borrows_test: $*" >&2
	exit 1
}

build_positive()
{
	backend=$1
	name=$2
	source="$fixture/$name.meh"
	output="$tmp/$backend-$name"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$name" \
		"$timeout" -k 5 90 "$compiler" build "$source" -o "$output" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend-$name.build.log" 2>&1; then
		cat "$tmp/$backend-$name.build.log" >&2
		fail "$backend rejected positive $name fixture"
	fi
	case "$name" in
		implicit_join_class) description='class borrow join' ;;
		implicit_join_record) description='record borrow join' ;;
		implicit_join_borrowed_self_alias) description='borrowed-self alias join' ;;
	esac
	printf 'discarded %s ok\n' "$description" > "$tmp/$name.expected.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/$name.expected.stderr"
	for workers in 1 4; do
		set +e
		MEHPROCS="$workers" MEH_LEAK=1 "$timeout" -k 5 10 "$output" \
			> "$tmp/$backend-$name-$workers.stdout" 2> "$tmp/$backend-$name-$workers.stderr"
		rc=$?
		set -e
		[ "$rc" -eq 0 ] || {
			cat "$tmp/$backend-$name-$workers.stdout" "$tmp/$backend-$name-$workers.stderr" >&2
			fail "$backend $name failed with MEHPROCS=$workers (status $rc)"
		}
		cmp -s "$tmp/$name.expected.stdout" "$tmp/$backend-$name-$workers.stdout" || {
			diff -u "$tmp/$name.expected.stdout" "$tmp/$backend-$name-$workers.stdout" >&2 || true
			fail "$backend $name stdout differs with MEHPROCS=$workers"
		}
		cmp -s "$tmp/$name.expected.stderr" "$tmp/$backend-$name-$workers.stderr" || {
			diff -u "$tmp/$name.expected.stderr" "$tmp/$backend-$name-$workers.stderr" >&2 || true
			fail "$backend $name stderr or leak report differs with MEHPROCS=$workers"
		}
	done
}

reject_borrow_violation()
{
	backend=$1
	name=$2
	diagnostic=$3
	source="$fixture/$name.meh"
	output="$tmp/$backend-$name"
	log="$tmp/$backend-$name.build.log"
	line=$(awk '
		/owner = new DiscardedBorrowItem\(2\)|free\(owner\)|owner = makeDiscardedBorrowRecord\(2\)|owner\.payload = new DiscardedBorrowItem\(2\)/ { print NR; exit }
	' "$source")
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$name" \
		"$timeout" -k 5 90 "$compiler" build "$source" -o "$output" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$log" 2>&1
	rc=$?
	set -e
	if [ -z "$line" ] || [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$output" ] || ! grep -Fq "$source:$line:" "$log" ||
		! grep -Fq "$diagnostic" "$log"; then
		cat "$log" >&2
		fail "$backend did not reject $name at line ${line:-unknown} with a source-labelled borrow diagnostic"
	fi
}

for backend in $backends; do
	for name in implicit_join_class implicit_join_record implicit_join_borrowed_self_alias; do
		build_positive "$backend" "$name"
	done
	for form in exprstmt underscore; do
		for kind in class_replace class_free record_replace record_field_replace; do
			case "$kind" in
				class_free) diagnostic="cannot destroy 'owner' while it is borrowed" ;;
				*) diagnostic='cannot mutate a value while it is borrowed' ;;
			esac
			reject_borrow_violation "$backend" "reject_${form}_${kind}" "$diagnostic"
		done
	done
done

if [ "$backends" = 'darwin-arm64 llvm' ]; then
	for name in implicit_join_class implicit_join_record implicit_join_borrowed_self_alias; do
		for workers in 1 4; do
			for suffix in stdout stderr; do
				cmp -s "$tmp/darwin-arm64-$name-$workers.$suffix" "$tmp/llvm-$name-$workers.$suffix" || {
					diff -u "$tmp/darwin-arm64-$name-$workers.$suffix" "$tmp/llvm-$name-$workers.$suffix" >&2 || true
					fail "direct and LLVM $name $suffix differ with MEHPROCS=$workers"
				}
			done
		done
	done
fi

echo 'discarded_coroutine_borrows_test: implicit joins, borrowed aliases, cleanup and discarded-task rejection pass'
