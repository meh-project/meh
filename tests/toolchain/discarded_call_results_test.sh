#!/bin/sh
set -eu
compiler=${1:?usage: discarded_call_results_test.sh COMPILER STDLIB [native|llvm|all]}
stdlib=${2:?usage: discarded_call_results_test.sh COMPILER STDLIB [native|llvm|all]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "${3:-native}" in native|all) backends='native' ;; llvm) backends='llvm' ;; *) exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-discarded-results.XXXXXX")
cleanup() { rc=$?; if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Discarded-result artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/discarded_call_results" "$tmp/source"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
failed=0
for backend in $backends; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then
		selection=llvm; linker=
		if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then linker="--linker=$MEH_TEST_LLVM_LINKER"; fi
	fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 120 "$compiler" build "$tmp/source" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib ${linker:+"$linker"} --force -o "$tmp/program" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; failed=1; continue
	fi
	for mode in roots origins ordinary coroutines interfaces output all; do
		: > "$tmp/expected.stdout"
		case "$mode" in coroutines|all) printf 'coroutine output\n' > "$tmp/expected.stdout" ;; esac
		case "$mode" in output|all) printf 'printline\n' >> "$tmp/expected.stdout" ;; esac
		for workers in 1 4; do
			stem=$backend-$mode-$workers
			case_exit=0
			MEH_LEAK=1 MEHPROCS="$workers" "$timeout" -k 2 20 "$tmp/program" "$mode" > "$tmp/$stem.stdout" 2> "$tmp/$stem.stderr" || case_exit=$?
			: > "$tmp/expected.stderr"
			case "$mode" in output|all) printf 'errorline\n' > "$tmp/expected.stderr" ;; esac
			printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' >> "$tmp/expected.stderr"
			if [ "$case_exit" != 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$stem.stdout" || ! cmp -s "$tmp/expected.stderr" "$tmp/$stem.stderr"; then
				printf 'Discarded call results: %s/%s/%s failed (exit %s)\n' "$backend" "$mode" "$workers" "$case_exit" >&2
				cat "$tmp/$stem.stdout" "$tmp/$stem.stderr" >&2; failed=1
			else printf 'Discarded call results: %s/%s/%s passed\n' "$backend" "$mode" "$workers"; fi
		done
	done
	rm "$tmp/program"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
exit "$failed"
