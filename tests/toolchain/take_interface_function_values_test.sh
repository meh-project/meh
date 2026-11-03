#!/bin/sh
set -eu
compiler=${1:?usage: take_interface_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_interface_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_interface_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/take_interface_function_values/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-interface-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'take interface function-value regression ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

negative()
{
	backend=$1
	route=$2
	mode=$3
	file="$tmp/$backend-$mode-$route.meh"
	cat > "$file" <<'MEH'
mut TakeInterfaceCallback:fn (value:take TakeInterfaceCallbackSource)
interface TakeInterfaceCallbackSource { fn read() int64 }
class TakeInterfaceCallbackProbe { fn read() int64 { ret 1 } }
class TakeInterfaceCallbackBox { callback:fn (value:take TakeInterfaceCallbackSource) }
@manual fn takeInterfaceCallbackStore(value:take TakeInterfaceCallbackSource) { free(value) }
MEH
	if [ "$mode" = borrowed ]; then
		printf 'fn invalid(value:borrow[TakeInterfaceCallbackSource])\n{\n' >> "$file"
	else
		printf 'fn main()\n{\n' >> "$file"
	fi
	case "$route" in
		typed) printf '\tcallback:fn (value:take TakeInterfaceCallbackSource) = takeInterfaceCallbackStore\n' >> "$file" ;;
		inferred) printf '\tcallback = takeInterfaceCallbackStore\n' >> "$file" ;;
		lambda) printf '\tcallback = fn (value:take TakeInterfaceCallbackSource) {}\n' >> "$file" ;;
		field) printf '\tbox = new TakeInterfaceCallbackBox\n\tbox.callback = takeInterfaceCallbackStore\n' >> "$file" ;;
		global) printf '\tTakeInterfaceCallback = takeInterfaceCallbackStore\n' >> "$file" ;;
	esac
	if [ "$mode" = borrowed ]; then
		case "$route" in
			typed|inferred|lambda) printf '\tcallback(value)\n' >> "$file" ;;
			field) printf '\tbox.callback(value)\n' >> "$file" ;;
			global) printf '\tTakeInterfaceCallback(value)\n' >> "$file" ;;
		esac
		printf '}\nfn main() { source:TakeInterfaceCallbackSource = new TakeInterfaceCallbackProbe; invalid(source) }\n' >> "$file"
		line=$(awk '/callback\(value\)|box\.callback\(value\)|TakeInterfaceCallback\(value\)/ { print NR; exit }' "$file")
	else
		printf '\tsource:TakeInterfaceCallbackSource = new TakeInterfaceCallbackProbe\n' >> "$file"
		case "$route" in
			typed|inferred|lambda) printf '\tcallback(take(source))\n' >> "$file" ;;
			field) printf '\tbox.callback(take(source))\n' >> "$file" ;;
			global) printf '\tTakeInterfaceCallback(take(source))\n' >> "$file" ;;
		esac
		printf '\tprintln(source.read())\n}\n' >> "$file"
		line=$(awk 'index($0, "println(source.read())") { print NR; exit }' "$file")
	fi
	log="$tmp/$backend-$mode-$route.log"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/$backend-$mode-$route-cache" \
		"$timeout" -k 5 60 "$compiler" build "$file" -o "$tmp/$backend-$mode-$route.o" \
		--stdlib "$stdlib" --force > "$log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$tmp/$backend-$mode-$route.o" ] || ! grep -Fq "$file:$line:" "$log"; then
		cat "$log" >&2
		echo "take_interface_function_values_test: $backend accepted $mode source through $route callback" >&2
		exit 1
	fi
	if [ "$mode" = borrowed ] && ! grep -Fq 'cannot transfer borrowed value' "$log"; then
		cat "$log" >&2
		echo "take_interface_function_values_test: $backend did not reject borrowed source through $route callback" >&2
		exit 1
	fi
	if [ "$mode" = moved ] && ! grep -Eiq 'moved|consumed|ownership' "$log"; then
		cat "$log" >&2
		echo "take_interface_function_values_test: $backend did not diagnose use after consume through $route callback" >&2
		exit 1
	fi
}

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "take_interface_function_values_test: $backend build failed" >&2
		exit 1
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "take_interface_function_values_test: $backend runtime exited with status $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		diff -u "$tmp/expected.stdout" "$tmp/$backend.stdout" >&2 || true
		diff -u "$tmp/expected.stderr" "$tmp/$backend.stderr" >&2 || true
		echo "take_interface_function_values_test: $backend output or leak report differs" >&2
		exit 1
	fi
	for route in typed inferred lambda field global; do
		negative "$backend" "$route" moved
		negative "$backend" "$route" borrowed
	done
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	cmp "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout"
	cmp "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr"
fi
echo 'take_interface_function_values_test: interface callback take, manual transfer, borrowed lifetime and use-after-consume diagnostics pass'
