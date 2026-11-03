#!/bin/sh
set -eu
compiler=${1:?usage: take_class_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_class_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_class_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/take_class_function_values/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-class-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'take class function-value regression ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" \
		> "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "take_class_function_values_test: $backend runtime exited with status $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		echo "take_class_function_values_test: $backend stdout differs from expected output" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		echo "take_class_function_values_test: $backend stderr differs from expected output" >&2
		exit 1
	fi

	for kind in inferred typed field global; do
		negative="$tmp/$kind.meh"
		cat > "$negative" <<'MEH'
mut TakeClassCallbackGlobal:TakeClassCallbackProbe
mut TakeClassCallback:fn (value:take TakeClassCallbackProbe)
class TakeClassCallbackProbe { value:int64; fn init(value:int64) { self.value = value } }
class TakeClassCallbackBox { callback:fn (value:take TakeClassCallbackProbe) }
@manual
fn takeClassCallbackStore(value:take TakeClassCallbackProbe) { TakeClassCallbackGlobal = move(value) }
fn main()
{
MEH
		case "$kind" in
			inferred) printf '\tcallback = takeClassCallbackStore\n\tsource = new TakeClassCallbackProbe(7)\n\tcallback(source)\n' >> "$negative" ;;
			typed) printf '\tcallback:fn (value:take TakeClassCallbackProbe) = takeClassCallbackStore\n\tsource = new TakeClassCallbackProbe(7)\n\tcallback(source)\n' >> "$negative" ;;
			field) printf '\tbox = new TakeClassCallbackBox\n\tbox.callback = takeClassCallbackStore\n\tsource = new TakeClassCallbackProbe(7)\n\tbox.callback(source)\n' >> "$negative" ;;
			global) printf '\tTakeClassCallback = takeClassCallbackStore\n\tsource = new TakeClassCallbackProbe(7)\n\tTakeClassCallback(source)\n' >> "$negative" ;;
		esac
		printf '\tprintln(source.value)\n}\n' >> "$negative"
		line=$(awk '/println\(source.value\)/ { print NR; exit }' "$negative")
		set +e
		MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-negative-$kind-cache" \
			"$timeout" -k 5 60 "$compiler" build "$negative" -o "$tmp/$backend-negative-$kind.o" \
			--stdlib "$stdlib" --force > "$tmp/$backend-negative-$kind.log" 2>&1
		rc=$?
		set -e
		if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
			[ -e "$tmp/$backend-negative-$kind.o" ] ||
			! grep -Fq "$negative:$line" "$tmp/$backend-negative-$kind.log" ||
			! grep -Eiq 'moved|consumed|ownership' "$tmp/$backend-negative-$kind.log"; then
			cat "$tmp/$backend-negative-$kind.log" >&2
			echo "take_class_function_values_test: $backend did not reject $kind callback use after consume" >&2
			exit 1
		fi
	done
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	for suffix in stdout stderr; do
		if ! cmp "$tmp/darwin-arm64.$suffix" "$tmp/llvm.$suffix"; then
			diff -u "$tmp/darwin-arm64.$suffix" "$tmp/llvm.$suffix" >&2 || true
			echo "take_class_function_values_test: direct and LLVM $suffix differ" >&2
			exit 1
		fi
	done
	if ! MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/direct-object-cache" \
		"$timeout" -k 5 60 "$compiler" build "$fixture" -o "$tmp/direct-object" \
		--stdlib "$stdlib" --force --verbose > "$tmp/direct-object.log" 2>&1; then
		cat "$tmp/direct-object.log" >&2
		exit 1
	fi
	if awk '{ for (i=1; i<=NF; i++) { n=split($i, part, "/"); if (part[n] == "llvm-mc" || part[n] == "opt" || part[n] == "llc") bad=1 } } END { exit !bad }' "$tmp/direct-object.log"; then
		cat "$tmp/direct-object.log" >&2
		echo 'take_class_function_values_test: direct object build invoked an LLVM code generator' >&2
		exit 1
	fi
fi
echo 'take_class_function_values_test: class callback take, automatic cleanup, manual transfer and use-after-consume diagnostics pass'
