#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?usage: duplicate_c_extern_test.sh COMPILER STDLIB}
stdlib=${2:?usage: duplicate_c_extern_test.sh COMPILER STDLIB}
root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")"
stdlib="$(cd "$stdlib" && pwd)"
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-duplicate-extern.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND_OBJECT_ONLY
export MEH_CACHE_DIR="$tmp/cache"
fixture="$root/tests/toolchain/fixtures/duplicate_c_extern"
printf 'duplicate C externs ok\n' > "$tmp/expected"
backends=(llvm)
case "$(uname -sm)" in Darwin\ arm64) backends+=(darwin-arm64) ;; esac
for backend in "${backends[@]}"; do
	for runtime in auto full; do
		binary="$tmp/$backend-$runtime"
		if ! MEH_BACKEND="${backend#darwin-arm64}" "$timeout" -k 5 120 "$compiler" build "$fixture/main.meh" \
			--stdlib "$stdlib" --runtime "$runtime" --static-runtime --static-stdlib --force -o "$binary" > "$binary.build.log" 2>&1; then
			cat "$binary.build.log" >&2; exit 1
		fi
		if ! "$timeout" -k 5 20 "$binary" > "$binary.stdout" 2> "$binary.stderr"; then
			cat "$binary.stdout" "$binary.stderr" >&2; exit 1
		fi
		cmp "$tmp/expected" "$binary.stdout"
		[[ ! -s $binary.stderr ]] || { cat "$binary.stderr" >&2; exit 1; }
	done
done
status=0
MEH_BACKEND=llvm "$timeout" -k 5 120 "$compiler" build "$fixture/conflicting.meh" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
	-o "$tmp/conflicting" > "$tmp/conflicting.log" 2>&1 || status=$?
if [[ $status == 0 || $status == 124 || $status == 137 ]] ||
	! rg -q "redefinition of function 'sqrt'" "$tmp/conflicting.log"; then
	cat "$tmp/conflicting.log" >&2
	echo 'duplicate_c_extern_test: conflicting prototypes must still fail verification' >&2
	exit 1
fi
echo 'duplicate_c_extern_test: identical imported/runtime prototypes share declarations; conflicting prototypes remain rejected'
