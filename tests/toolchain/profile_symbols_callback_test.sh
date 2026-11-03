#!/bin/sh
set -eu

compiler=${1:?usage: profile_symbols_callback_test.sh COMPILER STDLIB}
stdlib=${2:?usage: profile_symbols_callback_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'profile_symbols_callback_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/profile_symbols_callback/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-profile-symbols-callback.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "profile_symbols_callback_test: $*" >&2
	exit 1
}

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='llvm darwin-arm64' ;;
	*) backends=llvm ;;
esac

printf '41\n42\n' > "$tmp/expected.stdout"
for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" \
			-o "$tmp/$backend" --stdlib "$stdlib" --runtime full \
			--static-runtime --static-stdlib --profile-symbols --force \
			> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		fail "$backend build failed"
	fi
	set +e
	"$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	[ "$rc" -eq 0 ] || {
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		fail "$backend executable exited with status $rc"
	}
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		fail "$backend output differs"
	fi
	[ ! -s "$tmp/$backend.stderr" ] || {
		cat "$tmp/$backend.stderr" >&2
		fail "$backend executable wrote to stderr"
	}
	nm "$tmp/$backend" > "$tmp/$backend.symbols" 2>&1 || fail "could not inspect $backend symbols"
	for symbol in profiledNamedCallback profiledIndirectCallback; do
		grep -F "$symbol" "$tmp/$backend.symbols" >/dev/null || {
			cat "$tmp/$backend.symbols" >&2
			fail "$backend --profile-symbols binary lacks $symbol"
		}
	done
done

if [ "$backends" = 'llvm darwin-arm64' ]; then
	for suffix in stdout stderr; do
		if ! cmp "$tmp/llvm.$suffix" "$tmp/darwin-arm64.$suffix"; then
			diff -u "$tmp/llvm.$suffix" "$tmp/darwin-arm64.$suffix" >&2 || true
			fail "LLVM and direct $suffix differ"
		fi
	done
fi

echo 'profile symbols callback test: ok'
