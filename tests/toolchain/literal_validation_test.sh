#!/bin/sh
set -eu
compiler=${1:?usage: literal_validation_test.sh COMPILER STDLIB}
stdlib=${2:?usage: literal_validation_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-literal-validation.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "literal validation artefacts: $tmp" >&2; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
reject()
{
	status=0
	"$timeout" -k 2 30 "$compiler" check "$1" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || status=$?
	[ "$status" -eq 1 ] || {
		cat "$tmp/check.log" >&2; echo "unexpected rejection status $status: $1" >&2; exit 1
	}
	grep -Fq "$2" "$tmp/check.log" || { cat "$tmp/check.log" >&2; exit 1; }
}
reject "$root/tests/reject/invalid_unterminated_string.meh" 'unterminated string literal'
reject "$root/tests/reject/invalid_escaped_unterminated_string.meh" 'unterminated string literal'
reject "$root/tests/reject/invalid_integer_literal.meh" 'invalid or out-of-range integer literal'
reject "$root/tests/reject/invalid_enum_value.meh" 'invalid or out-of-range enum value'
for fixture in invalid_duplicate_enum_entry invalid_implicit_enum_overflow; do
	message="duplicate enum entry 'Value' in Limit"
	if [ "$fixture" = invalid_implicit_enum_overflow ]; then message="implicit enum value overflows int64 for 'Overflow' in Limit"; fi
	reject "$root/tests/reject/$fixture.meh" "$message"
	mkdir -p "$tmp/$fixture/broken"
	printf '@mod broken\n' > "$tmp/$fixture/broken/value.meh"
	cat "$root/tests/reject/$fixture.meh" >> "$tmp/$fixture/broken/value.meh"
	printf '@inc ./broken\nfn main() {}\n' > "$tmp/$fixture/main.meh"
	reject "$tmp/$fixture/main.meh" "$message"
done
mkdir -p "$tmp/enum/broken"
printf '@mod broken\n' > "$tmp/enum/broken/value.meh"
cat "$root/tests/reject/invalid_enum_value.meh" >> "$tmp/enum/broken/value.meh"
printf '@inc ./broken\nfn main() { println(broken.Limit.Value) }\n' > "$tmp/enum/main.meh"
reject "$tmp/enum/main.meh" 'invalid or out-of-range enum value'
grep -Fq 'value.meh:2:22' "$tmp/check.log" || { cat "$tmp/check.log" >&2; exit 1; }
index=0
for literal in 0x 0b2 0o8 18446744073709551616 0x10000000000000000; do
	index=$((index + 1))
	mkdir -p "$tmp/integer-$index/broken"
	printf '@mod broken\nconst Value:uint64 = %s\n' "$literal" > "$tmp/integer-$index/broken/value.meh"
	printf '@inc ./broken\nfn main() { println(broken.Value) }\n' > "$tmp/integer-$index/main.meh"
	reject "$tmp/integer-$index/broken/value.meh" 'invalid or out-of-range integer literal'
	reject "$tmp/integer-$index/main.meh" 'invalid or out-of-range integer literal'
	grep -Fq 'value.meh:2:22' "$tmp/check.log" || { cat "$tmp/check.log" >&2; exit 1; }
done
for fixture in invalid_empty_rune invalid_multiple_runes; do
	reject "$root/tests/reject/$fixture.meh" 'rune literal must contain exactly one Unicode code point'
	mkdir -p "$tmp/$fixture/broken"
	printf '@mod broken\n' > "$tmp/$fixture/broken/value.meh"
	cat "$root/tests/reject/$fixture.meh" >> "$tmp/$fixture/broken/value.meh"
	printf '@inc ./broken\nfn main() { println(broken.Value) }\n' > "$tmp/$fixture/main.meh"
	reject "$tmp/$fixture/main.meh" 'rune literal must contain exactly one Unicode code point'
	grep -Fq 'value.meh:2:20' "$tmp/check.log" || { cat "$tmp/check.log" >&2; exit 1; }
done
for kind in unterminated utf8 overlong surrogate unicode-range; do
	mkdir -p "$tmp/$kind/broken"
	printf '@inc ./broken\nfn main() { println(broken.Value) }\n' > "$tmp/$kind/main.meh"
	printf '@mod broken\nconst Value:string = "' > "$tmp/$kind/broken/value.meh"
	message='invalid UTF-8 in string literal'
	case "$kind" in
		unterminated) printf 'abc' >> "$tmp/$kind/broken/value.meh"; message='unterminated string literal' ;;
		utf8) printf '\377"' >> "$tmp/$kind/broken/value.meh" ;;
		overlong) printf '\340\200\200"' >> "$tmp/$kind/broken/value.meh" ;;
		surrogate) printf '\355\240\200"' >> "$tmp/$kind/broken/value.meh" ;;
		unicode-range) printf '\364\220\200\200"' >> "$tmp/$kind/broken/value.meh" ;;
	esac
	reject "$tmp/$kind/broken/value.meh" "$message"
	reject "$tmp/$kind/main.meh" "$message"
	grep -Fq 'value.meh:2:22' "$tmp/check.log" || { cat "$tmp/check.log" >&2; exit 1; }
done
printf 'literal validation ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
printf 'rune values 39 34 92 27 10 233 38634 128578\n' > "$tmp/runes.expected"
for backend in native llvm; do
	for fixture in literal_validation rune_values; do
		output="$tmp/$backend-$fixture"
		expected="$tmp/expected.stdout"
		if [ "$fixture" = rune_values ]; then expected="$tmp/runes.expected"; fi
		MEH_BACKEND="${backend#native}" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" build \
			"$root/tests/toolchain/fixtures/$fixture/main.meh" --stdlib "$stdlib" \
			--runtime full --static-runtime --static-stdlib --force -o "$output" > "$output.build.log" 2>&1 || {
			cat "$output.build.log" >&2; exit 1
		}
		MEH_LEAK=1 "$timeout" -k 2 10 "$output" > "$output.stdout" 2> "$output.stderr" || {
			cat "$output.stdout" "$output.stderr" >&2; exit 1
		}
		cmp "$expected" "$output.stdout"
		cmp "$tmp/expected.stderr" "$output.stderr"
	done
done
echo 'literal validation: root/import rejection, shared parser diagnostics and rune values pass on both backends'
