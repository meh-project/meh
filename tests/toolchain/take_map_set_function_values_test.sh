#!/bin/sh
set -eu
compiler=${1:?usage: take_map_set_function_values_test.sh COMPILER STDLIB}
stdlib=${2:?usage: take_map_set_function_values_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'take_map_set_function_values_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;;
	*) backends=llvm ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/take_map_set_function_values"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-take-map-set-function-values.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

negative()
{
	backend=$1
	kind=$2
	mode=$3
	case "$kind" in
		map)
			type='map[int64]int64'
			callback='fn (values:take[map[int64]int64])'
			borrowed='borrow[map[int64]int64]'
			initializer='new(map[int64]int64)'
			length='source.len()'
			;;
		set)
			type='set[string]'
			callback='fn (values:take[set[string]])'
			borrowed='borrow[set[string]]'
			initializer='new(set[string])'
			length='source.len()'
			;;
	esac
	file="$tmp/$backend-$kind-$mode.meh"
	{
		printf 'fn takeMapSetCallbackDiscard(values:take[%s]) {}\n' "$type"
		if [ "$mode" = borrowed ]; then
			printf 'fn invalid(source:%s)\n{\n' "$borrowed"
		else
			printf 'fn main()\n{\n'
		fi
		if [ "$mode" = moved ] || [ "$mode" = borrowed ]; then
			if [ "$mode" = moved ] && [ "$kind" = map ]; then printf '\tcallback:%s = takeMapSetCallbackDiscard\n' "$callback"
			elif [ "$mode" = moved ]; then printf '\tcallback = takeMapSetCallbackDiscard\n'
			else
				# The borrowed-source case intentionally exercises both signature forms.
				if [ "$kind" = map ]; then printf '\tcallback:%s = takeMapSetCallbackDiscard\n' "$callback"
				else printf '\tcallback = takeMapSetCallbackDiscard\n'
				fi
			fi
		fi
		if [ "$mode" = moved ]; then
			printf '\tsource:%s = %s\n\tcallback(take(source))\n\tprintln(%s)\n}\n' "$type" "$initializer" "$length"
		elif [ "$mode" = borrowed ]; then
			printf '\tcallback(source)\n}\nfn main() { source:%s = %s; invalid(source) }\n' "$type" "$initializer"
		fi
	} > "$file"
	case "$mode" in
		moved) line=$(awk 'index($0, "println(source.len())") { print NR; exit }' "$file") ;;
		borrowed) line=$(awk '/callback\(source\)/ { print NR; exit }' "$file") ;;
	esac
	log="$tmp/$backend-$kind-$mode.log"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$kind-$mode" \
		"$timeout" -k 5 60 "$compiler" build "$file" -o "$tmp/$backend-$kind-$mode.out" \
		--stdlib "$stdlib" --force > "$log" 2>&1
	rc=$?
	set -e
	if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		[ -e "$tmp/$backend-$kind-$mode.out" ] || ! grep -Fq "$file:$line:" "$log"; then
		cat "$log" >&2
		echo "take_map_set_function_values_test: $backend did not reject $kind $mode source at the expected line" >&2
		exit 1
	fi
	if [ "$mode" = borrowed ] && ! grep -Fq 'cannot transfer borrowed value' "$log"; then
		cat "$log" >&2
		echo "take_map_set_function_values_test: $backend did not diagnose borrowed $kind transfer" >&2
		exit 1
	fi
	if [ "$mode" = moved ] && ! grep -Eiq 'moved|consumed|ownership' "$log"; then
		cat "$log" >&2
		echo "take_map_set_function_values_test: $backend did not diagnose $kind use after consume" >&2
		exit 1
	fi
}

for backend in $backends; do
	for kind in map set; do
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$kind" \
			"$timeout" -k 5 90 "$compiler" build "$fixture/$kind.meh" -o "$tmp/$backend-$kind" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force \
			> "$tmp/$backend-$kind.build.log" 2>&1; then
			cat "$tmp/$backend-$kind.build.log" >&2
			echo "take_map_set_function_values_test: $backend $kind build failed" >&2
			exit 1
		fi
		printf 'take %s function-value regression ok\n' "$kind" > "$tmp/$kind.expected.stdout"
		printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/$kind.expected.stderr"
		set +e
		MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend-$kind" \
			> "$tmp/$backend-$kind.stdout" 2> "$tmp/$backend-$kind.stderr"
		rc=$?
		set -e
		if [ "$rc" -ne 0 ]; then
			cat "$tmp/$backend-$kind.stdout" "$tmp/$backend-$kind.stderr" >&2
			echo "take_map_set_function_values_test: $backend $kind runtime exited with status $rc" >&2
			exit 1
		fi
		for suffix in stdout stderr; do
			if ! cmp "$tmp/$kind.expected.$suffix" "$tmp/$backend-$kind.$suffix"; then
				diff -u "$tmp/$kind.expected.$suffix" "$tmp/$backend-$kind.$suffix" >&2 || true
				echo "take_map_set_function_values_test: $backend $kind $suffix or leak report differs" >&2
				exit 1
			fi
		done
		negative "$backend" "$kind" borrowed
		negative "$backend" "$kind" moved
	done
done

if [ "$backends" = 'darwin-arm64 llvm' ]; then
	for kind in map set; do
		for suffix in stdout stderr; do
			cmp "$tmp/darwin-arm64-$kind.$suffix" "$tmp/llvm-$kind.$suffix"
		done
	done
fi
echo 'take_map_set_function_values_test: map/set callback take, borrowed lifetime, cleanup and ownership diagnostics pass'
