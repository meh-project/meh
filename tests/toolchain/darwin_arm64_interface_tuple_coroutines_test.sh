#!/usr/bin/env bash
set -eo pipefail

compiler=${1:?usage: darwin_arm64_interface_tuple_coroutines_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_interface_tuple_coroutines_test.sh COMPILER STDLIB}
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture="$MEH_BENCH_ROOT/darwin-arm64/interface_tuple_coroutines.meh"
timeout=${TIMEOUT:-$(command -v timeout || command -v gtimeout || true)}

if [[ -z "$timeout" ]]; then
	echo 'darwin_arm64_interface_tuple_coroutines_test: timeout or gtimeout is required' >&2
	exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-tuple-coroutines.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
printf 'interface tuple coroutine ok\n' > "$tmp/expected.stdout"
printf 'interface tuple coroutine stderr ok\nmeh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for sanitizer in none address; do
	flags=()
	if [[ "$sanitizer" == address ]]; then flags+=(--sanitize=address); fi
	for backend in llvm darwin-arm64; do
		binary="$tmp/$backend-$sanitizer"
		cache="$tmp/cache-$backend-$sanitizer"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 \
			"$compiler" build "$fixture" --stdlib "$stdlib" --runtime full \
			--static-runtime --static-stdlib --force "${flags[@]}" -o "$binary" \
			>"$binary.build.log" 2>&1; then
			cat "$binary.build.log" >&2
			echo "darwin_arm64_interface_tuple_coroutines_test: $backend $sanitizer build failed" >&2
			exit 1
		fi
		if ! MEH_LEAK=1 "$timeout" -k 5 60 "$binary" >"$binary.stdout" 2>"$binary.stderr"; then
			cat "$binary.stdout" "$binary.stderr" >&2
			echo "darwin_arm64_interface_tuple_coroutines_test: $backend $sanitizer execution failed" >&2
			exit 1
		fi
		if ! cmp -s "$tmp/expected.stdout" "$binary.stdout" || ! cmp -s "$tmp/expected.stderr" "$binary.stderr"; then
			diff -u "$tmp/expected.stdout" "$binary.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$binary.stderr" >&2 || true
			echo "darwin_arm64_interface_tuple_coroutines_test: $backend $sanitizer output differed" >&2
			exit 1
		fi
	done
done

echo 'darwin_arm64_interface_tuple_coroutines_test: inline and heap-backed interface tuple packs pass both backends and address sanitization with zero leaks'
