#!/bin/sh
set -eu
compiler=${1:?usage: take_collection_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_collection_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_collection_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/take_collection_function_values/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-collection-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'take collection function-value regression ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "take_collection_function_values_test: $backend build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" \
		> "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "take_collection_function_values_test: $backend runtime exited with status $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		echo "take_collection_function_values_test: $backend stdout differs from expected output" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		echo "take_collection_function_values_test: $backend stderr differs from expected output" >&2
		exit 1
	fi

	for kind in typed inferred lambda field global; do
		negative="$tmp/$backend-$kind.meh"
		cat > "$negative" <<'MEH'
mut TakeCollectionCallbackGlobal:[]TakeCollectionCallbackProbe
mut TakeCollectionCallback:fn (values:take[[]TakeCollectionCallbackProbe])
class TakeCollectionCallbackProbe { fn deinit() {} }
class TakeCollectionCallbackBox { callback:fn (values:take[[]TakeCollectionCallbackProbe]) }
@manual fn takeCollectionCallbackStore(values:take[[]TakeCollectionCallbackProbe]) { TakeCollectionCallbackGlobal = move(values) }
fn main()
{
MEH
		case "$kind" in
			typed) printf '\tcallback:fn (values:take[[]TakeCollectionCallbackProbe]) = takeCollectionCallbackStore\n\tsource:[]TakeCollectionCallbackProbe = new([]TakeCollectionCallbackProbe)\n\tsource.append(new TakeCollectionCallbackProbe)\n\tcallback(source)\n' >> "$negative" ;;
			inferred) printf '\tcallback = takeCollectionCallbackStore\n\tsource:[]TakeCollectionCallbackProbe = new([]TakeCollectionCallbackProbe)\n\tsource.append(new TakeCollectionCallbackProbe)\n\tcallback(source)\n' >> "$negative" ;;
			lambda) printf '\tcallback = fn (values:take[[]TakeCollectionCallbackProbe]) {}\n\tsource:[]TakeCollectionCallbackProbe = new([]TakeCollectionCallbackProbe)\n\tsource.append(new TakeCollectionCallbackProbe)\n\tcallback(source)\n' >> "$negative" ;;
			field) printf '\tbox = new TakeCollectionCallbackBox\n\tbox.callback = takeCollectionCallbackStore\n\tsource:[]TakeCollectionCallbackProbe = new([]TakeCollectionCallbackProbe)\n\tsource.append(new TakeCollectionCallbackProbe)\n\tbox.callback(source)\n' >> "$negative" ;;
			global) printf '\tTakeCollectionCallback = takeCollectionCallbackStore\n\tsource:[]TakeCollectionCallbackProbe = new([]TakeCollectionCallbackProbe)\n\tsource.append(new TakeCollectionCallbackProbe)\n\tTakeCollectionCallback(source)\n' >> "$negative" ;;
		esac
		printf '\tprintln(len(source))\n}\n' >> "$negative"
		line=$(awk '/println\(len\(source\)\)/ { print NR; exit }' "$negative")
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
			echo "take_collection_function_values_test: $backend did not reject $kind callback use after consume" >&2
			exit 1
		fi
		borrowed="$tmp/$backend-borrowed-$kind.meh"
		cat > "$borrowed" <<'MEH'
mut TakeCollectionCallback:fn (values:take[[]TakeCollectionCallbackProbe])
class TakeCollectionCallbackProbe {}
class TakeCollectionCallbackBox { callback:fn (values:take[[]TakeCollectionCallbackProbe]) }
@manual fn takeCollectionCallbackStore(values:take[[]TakeCollectionCallbackProbe]) { TakeCollectionCallbackGlobal = move(values) }
fn invalid(source:borrow[[]TakeCollectionCallbackProbe])
{
MEH
		case "$kind" in
			typed) printf '\tcallback:fn (values:take[[]TakeCollectionCallbackProbe]) = takeCollectionCallbackStore\n\tcallback(source)\n' >> "$borrowed" ;;
			inferred) printf '\tcallback = takeCollectionCallbackStore\n\tcallback(source)\n' >> "$borrowed" ;;
			lambda) printf '\tcallback = fn (values:take[[]TakeCollectionCallbackProbe]) {}\n\tcallback(source)\n' >> "$borrowed" ;;
			field) printf '\tbox = new TakeCollectionCallbackBox\n\tbox.callback = takeCollectionCallbackStore\n\tbox.callback(source)\n' >> "$borrowed" ;;
			global) printf '\tTakeCollectionCallback = takeCollectionCallbackStore\n\tTakeCollectionCallback(source)\n' >> "$borrowed" ;;
		esac
		printf '}\nfn main() { source:[]TakeCollectionCallbackProbe = new([]TakeCollectionCallbackProbe); invalid(source) }\n' >> "$borrowed"
		line=$(awk '/callback\(source\)|box\.callback\(source\)|TakeCollectionCallback\(source\)/ { print NR; exit }' "$borrowed")
		set +e
		MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-borrowed-$kind-cache" \
			"$timeout" -k 5 60 "$compiler" build "$borrowed" -o "$tmp/$backend-borrowed-$kind.o" \
			--stdlib "$stdlib" --force > "$tmp/$backend-borrowed-$kind.log" 2>&1
		rc=$?
		set -e
		if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
			[ -e "$tmp/$backend-borrowed-$kind.o" ] ||
			! grep -Fq "$borrowed:$line:" "$tmp/$backend-borrowed-$kind.log" ||
			! grep -Fq 'cannot transfer borrowed value' "$tmp/$backend-borrowed-$kind.log"; then
			cat "$tmp/$backend-borrowed-$kind.log" >&2
			echo "take_collection_function_values_test: $backend accepted borrowed collection in $kind callback" >&2
			exit 1
		fi
		done
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	for suffix in stdout stderr; do
		if ! cmp "$tmp/darwin-arm64.$suffix" "$tmp/llvm.$suffix"; then
			diff -u "$tmp/darwin-arm64.$suffix" "$tmp/llvm.$suffix" >&2 || true
			echo "take_collection_function_values_test: direct and LLVM $suffix differ" >&2
			exit 1
		fi
	done
fi
echo 'take_collection_function_values_test: callback take, automatic collection cleanup, borrowed lifetime and use-after-consume diagnostics pass'
