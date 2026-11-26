#!/bin/sh
set -eu
compiler=${1:?usage: manual_implicit_storage_test.sh COMPILER STDLIB [native|llvm|all]}
stdlib=${2:?usage: manual_implicit_storage_test.sh COMPILER STDLIB [native|llvm|all]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "${3:-native}" in native|all) backends='native' ;; llvm) backends='llvm' ;; *) exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-manual-storage.XXXXXX")
cleanup() { rc=$?; if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Manual-storage artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/manual_implicit_storage" "$tmp/source"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then
		selection=llvm; linker=
		if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then linker="--linker=$MEH_TEST_LLVM_LINKER"; fi
	fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 120 "$compiler" build "$tmp/source" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib ${linker:+"$linker"} --force -o "$tmp/program" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	for mode in locals returns parameters explicit cancel all; do
		if ! MEH_LEAK=1 MEHPROCS=1 "$timeout" -k 2 20 "$tmp/program" "$mode" > "$tmp/stdout" 2> "$tmp/stderr"; then
			echo "$backend $mode failed" >&2; cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
		fi
		test ! -s "$tmp/stdout"
		cmp "$tmp/expected.stderr" "$tmp/stderr"
	done
	if ! MEH_LEAK=1 MEHPROCS=4 "$timeout" -k 2 20 "$tmp/program" all > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
	fi
	test ! -s "$tmp/stdout"
	cmp "$tmp/expected.stderr" "$tmp/stderr"
	rm "$tmp/program"
	printf 'Manual implicit storage: %s passed\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
