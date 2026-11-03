#!/bin/sh
# Positive acceptance gate for direct Darwin/arm64 language completeness.
# This focused gate does not replace the broader language and runtime suites.
set -eu

compiler=${1:?usage: darwin_arm64_completeness_test.sh COMPILER STDLIB [FIXTURE ...]}
stdlib=${2:?usage: darwin_arm64_completeness_test.sh COMPILER STDLIB [FIXTURE ...]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
fixture_dir=$MEH_BENCH_ROOT/darwin-arm64/completeness
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-arm64-completeness.XXXXXX") || exit 1
cleanup() {
	rc=$?
	if [ "$rc" -eq 0 ]; then
		rm -rf "$tmp"
	else
		printf 'preserving failed completeness artifacts: %s (exit %s)\n' "$tmp" "$rc" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

failures=
passed=0
failed=0

expected_output() {
	case "$1" in
		take) printf 'take ok\n' ;;
		share) printf 'share ok\n' ;;
		mutex) printf 'mutex ok\n' ;;
		waitgroup) printf 'waitgroup ok\n' ;;
		borrowed_record) printf '7\n' ;;
		channel_list) printf 'channel list ok\n' ;;
		*) return 1 ;;
	esac
}

check_fixture() {
	name=$1
	source=$fixture_dir/$name.meh
	if [ ! -f "$source" ] || ! expected_output "$name" > "$tmp/expected.stdout"; then
		printf 'unknown or missing fixture: %s\n' "$name" >&2
		failures="$failures\n  $name: missing fixture or expected output"
		failed=$((failed + 1))
		return
	fi

	for backend in llvm darwin-arm64; do
		work=$tmp/$name/$backend
		mkdir -p "$work"
		build_log=$work/build.log
		if MEH_BACKEND=${backend#darwin-arm64} MEH_CACHE_DIR=$tmp/cache/$backend \
			gtimeout -k 5 90 "$compiler" build "$source" -o "$work/program" \
			--stdlib "$stdlib" --static-runtime --static-stdlib --force > "$build_log" 2>&1; then
			probe_rc=0
		else
			probe_rc=$?
		fi
		if [ "$probe_rc" -ne 0 ]; then
			printf '%s/%s: build exited %s\n' "$name" "$backend" "$probe_rc" >&2
			cat "$build_log" >&2
			failures="$failures\n  $name ($backend): build exited $probe_rc"
			failed=$((failed + 1))
			continue
		fi

		if gtimeout -k 2 10 "$work/program" > "$work/stdout" 2> "$work/stderr"; then
			probe_rc=0
		else
			probe_rc=$?
		fi
		case $probe_rc in
			0) ;;
			*)
				printf '%s/%s: runtime exited %s\n' "$name" "$backend" "$probe_rc" >&2
				cat "$work/stdout" "$work/stderr" >&2
				failures="$failures\n  $name ($backend): runtime exited $probe_rc"
				failed=$((failed + 1))
				continue
			;;
		esac
		if ! cmp -s "$tmp/expected.stdout" "$work/stdout" || [ -s "$work/stderr" ]; then
			printf '%s/%s: output differs (status 0)\n' "$name" "$backend" >&2
			printf 'stdout:\n' >&2; cat "$work/stdout" >&2
			printf 'stderr:\n' >&2; cat "$work/stderr" >&2
			failures="$failures\n  $name ($backend): expected stdout differed or stderr was non-empty"
			failed=$((failed + 1))
			continue
		fi
		passed=$((passed + 1))
		printf '%s/%s: pass\n' "$name" "$backend"
	done
}

if [ "$#" -gt 2 ]; then
	shift 2
	for name do check_fixture "$name"; done
else
	for name in take share mutex waitgroup borrowed_record channel_list; do
		check_fixture "$name"
	done
fi

printf 'Darwin/arm64 completeness gate: %s backend-fixture checks passed, %s failed\n' "$passed" "$failed"
if [ "$failed" -gt 0 ]; then
	printf 'Known failing feature checks:%b\n' "$failures" >&2
	exit 1
fi
