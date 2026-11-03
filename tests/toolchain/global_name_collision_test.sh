#!/bin/sh
set -eu
compiler=${1:?usage: global_name_collision_test.sh COMPILER STDLIB}
stdlib=${2:?usage: global_name_collision_test.sh COMPILER STDLIB}
linkage=${3:-shared}
case "$linkage" in
	shared) set -- ;;
	static) set -- --static-runtime --static-stdlib ;;
	*) echo 'global_name_collision_test: linkage must be shared or static' >&2; exit 2 ;;
esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'global_name_collision_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/global_name_collision/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-global-name-collision.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "global_name_collision_test: preserving failure artifacts at $tmp" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'global name collision ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
mkdir "$tmp/runtime-first"
cp -R "$root/tests/toolchain/fixtures/global_name_collision/helpers" "$tmp/runtime-first/"
{ printf '@inc runtime\n'; cat "$fixture"; } > "$tmp/runtime-first/main.meh"
for source in custom default runtime-first; do
	case "$source" in
		custom) sourcefile="$fixture" ;;
		default) sourcefile="$root/tests/toolchain/fixtures/global_name_collision/primary.meh" ;;
		runtime-first) sourcefile="$tmp/runtime-first/main.meh" ;;
	esac
	for backend in darwin-arm64 llvm; do
		name="$source-$backend"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$name-cache" "$timeout" -k 10 90 "$compiler" \
			build "$sourcefile" --stdlib "$stdlib" --runtime full --workers 4 --debug-info --force \
			"$@" -o "$tmp/$name" > "$tmp/$name.build.log" 2>&1; then
			cat "$tmp/$name.build.log" >&2
			echo "global_name_collision_test: $name build failed" >&2
			exit 1
		fi
		set +e
		MEHPROCS=4 MEH_LEAK=1 "$timeout" -k 5 10 "$tmp/$name" > "$tmp/$name.stdout" 2> "$tmp/$name.stderr"
		rc=$?
		set -e
		if [ "$rc" -ne 0 ]; then
			cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
			echo "global_name_collision_test: $name exited with status $rc" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$name.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$name.stderr"; then
			diff -u "$tmp/expected.stdout" "$tmp/$name.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$name.stderr" >&2 || true
			echo "global_name_collision_test: $name output or leak report differs" >&2
			exit 1
		fi
	done
done
if ! MEH_BACKEND=llvm MEH_CACHE_DIR="$tmp/tsan-cache" "$timeout" -k 10 90 "$compiler" \
	build "$root/tests/toolchain/fixtures/global_name_collision/primary.meh" --stdlib "$stdlib" \
	--runtime full --workers 4 --debug-info --sanitize=thread --force "$@" -o "$tmp/tsan" \
	> "$tmp/tsan.build.log" 2>&1; then
	cat "$tmp/tsan.build.log" >&2
	echo 'global_name_collision_test: LLVM thread-sanitized build failed' >&2
	exit 1
fi
if ! MEHPROCS=4 MEH_LEAK=1 TSAN_OPTIONS=halt_on_error=1:exitcode=66 "$timeout" -k 5 30 \
	"$tmp/tsan" > "$tmp/tsan.stdout" 2> "$tmp/tsan.stderr"; then
	cat "$tmp/tsan.stdout" "$tmp/tsan.stderr" >&2
	echo 'global_name_collision_test: LLVM thread-sanitized run failed' >&2
	exit 1
fi
cmp "$tmp/expected.stdout" "$tmp/tsan.stdout"
cmp "$tmp/expected.stderr" "$tmp/tsan.stderr"
echo "global_name_collision_test: $linkage primary/runtime/module globals and LLVM TSan execution passed"
