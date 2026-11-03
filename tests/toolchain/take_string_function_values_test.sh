#!/bin/sh
set -eu
compiler=${1:?usage: take_string_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_string_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_string_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/take_string_function_values/main.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-string-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'take string/error function-value regression ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"

fail()
{
	echo "take_string_function_values_test: $*" >&2
	exit 1
}

negative_borrow()
{
	backend=$1
	kind=$2
	route=$3
	type=$kind
	if [ "$kind" = string ]; then source='"borrowed"'; else source='error("borrowed")'; fi
	file="$tmp/borrow-$kind-$route.meh"
	cat > "$file" <<MEH
mut Callback:fn (value:take $type)
class CallbackBox { callback:fn (value:take $type) }
fn consume(value:take $type) {}
fn invalid(value:borrow $type)
{
MEH
	case "$route" in
		typed) printf '\tcallback:fn (value:take %s) = consume\n\tcallback(value)\n' "$type" >> "$file" ;;
		inferred) printf '\tcallback = consume\n\tcallback(value)\n' >> "$file" ;;
		lambda) printf '\tcallback:fn (value:take %s) = fn (value:take %s) {}\n\tcallback(value)\n' "$type" "$type" >> "$file" ;;
		field) printf '\tbox = new CallbackBox\n\tbox.callback = consume\n\tbox.callback(value)\n' >> "$file" ;;
		global) printf '\tCallback = consume\n\tCallback(value)\n' >> "$file" ;;
	esac
	printf '}\nfn main() { invalid(%s) }\n' "$source" >> "$file"
	line=$(awk '/\(value\)/ { line=NR } END { print line }' "$file")
	out="$tmp/$backend-borrow-$kind-$route.o"
	log="$tmp/$backend-borrow-$kind-$route.log"
	if MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-$backend-borrow-$kind-$route" \
		"$timeout" -k 5 90 "$compiler" build "$file" -o "$out" --stdlib "$stdlib" --force > "$log" 2>&1; then
		cat "$log" >&2
		fail "$backend accepted borrowed $kind in $route callback"
	fi
	if ! grep -Fq "$file:$line:" "$log" || ! grep -Fq 'cannot transfer borrowed value' "$log" || [ -e "$out" ]; then
		cat "$log" >&2
		fail "$backend did not source-label borrowed $kind rejection in $route callback"
	fi
}

negative_after_take()
{
	backend=$1
	kind=$2
	route=$3
	type=$kind
	if [ "$kind" = string ]; then
		source='freshString()'
		fresh='fn freshString() string { ret "owned" + "!" }'
		use='println(source)'
	else
		source='freshError()'
		fresh='fn freshError() error { ret error("owned!") }'
		use='println(source.str())'
	fi
	file="$tmp/after-take-$kind.meh"
	case "$route" in
		callback) call='callback(source)' ;;
		ordinary) call='consume(source)' ;;
	esac
	cat > "$file" <<MEH
fn consume(value:take $type) {}
$fresh
fn main()
{
	callback:fn (value:take $type) = consume
	source = $source
	$call
	$use
}
MEH
	line=$(awk '/println\(/ { print NR; exit }' "$file")
	out="$tmp/$backend-after-take-$kind-$route.o"
	log="$tmp/$backend-after-take-$kind-$route.log"
	if MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/cache-$backend-after-take-$kind-$route" \
		"$timeout" -k 5 90 "$compiler" build "$file" -o "$out" --stdlib "$stdlib" --force > "$log" 2>&1; then
		cat "$log" >&2
		fail "$backend accepted use of consumed $kind $route source"
	fi
	if ! grep -Fq "$file:$line:" "$log" || ! grep -Eiq 'moved|consumed|ownership' "$log" || [ -e "$out" ]; then
		cat "$log" >&2
		fail "$backend did not source-label consumed $kind $route use"
	fi
}

for backend in $backends; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-positive" \
		"$timeout" -k 5 90 "$compiler" build "$fixture" -o "$tmp/$backend" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		fail "$backend positive string/error callback fixture failed to build"
	fi
	set +e
	MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	[ "$rc" -eq 0 ] || { cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; fail "$backend positive fixture exited $rc"; }
	cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || fail "$backend stdout differs"
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr" || fail "$backend leak report differs"

	for kind in string error; do
		for route in typed inferred lambda field global; do
			negative_borrow "$backend" "$kind" "$route"
		done
		for route in callback ordinary; do
			negative_after_take "$backend" "$kind" "$route"
		done
	done
done
if [ "$backends" = 'darwin-arm64 llvm' ]; then
	cmp "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout" || fail 'backend stdout differs'
	cmp "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr" || fail 'backend stderr differs'
fi
echo 'take_string_function_values_test: string/error callback transfers, cleanup and borrowed/moved-source diagnostics pass'
