#!/bin/sh
set -eu
compiler=${1:?usage: global_move_test.sh COMPILER STDLIB}
stdlib=${2:?usage: global_move_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'global_move_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/global_move/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-global-move.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'global move/take ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		exit 1
	fi
	if ! MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "global_move_test: $backend global transfers failed at runtime" >&2
		exit 1
	fi
	cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || {
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		exit 1
	}
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr" || {
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		exit 1
	}

	constant="$tmp/$backend-constant.meh"
	cat > "$constant" <<'MEH'
const GlobalMoveConstant:int64 = 7
fn main() { value = move(GlobalMoveConstant); println(value) }
MEH
	line=$(awk '/move\(GlobalMoveConstant\)/ { print NR; exit }' "$constant")
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-$backend-constant" \
		"$timeout" -k 5 60 "$compiler" build "$constant" -o "$tmp/$backend-constant.o" \
		--stdlib "$stdlib" --force > "$tmp/$backend-constant.log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] || [ -e "$tmp/$backend-constant.o" ] ||
		! grep -Fq "$constant:$line:" "$tmp/$backend-constant.log" ||
		! grep -Fq "cannot consume constant 'GlobalMoveConstant'" "$tmp/$backend-constant.log"; then
		cat "$tmp/$backend-constant.log" >&2
		echo "global_move_test: $backend did not reject moving an immutable constant" >&2
		exit 1
	fi
done
echo 'global_move_test: mutable global move/take and immutable constant rejection pass'
