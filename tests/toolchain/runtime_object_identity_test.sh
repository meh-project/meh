#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime-identity.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
normaliser="$root/scripts/normalise-runtime-object.pl"
source_a="$tmp/cache/runtime-static/1234abcd/meh_runtime_static.meh"
source_b="$tmp/cache/runtime-static/9876fedc/meh_runtime_static.meh"
# Build independent minimal ARM64 Mach-O objects with one C-string section.
# Bytes after that section stand in for code and must remain untouched.
make_object() {
	perl -e '
		my ($source, $extra, $code, $flags) = @ARGV;
		my $strings = $source . "\0" . $extra . "\0";
		my $offset = 32 + 72 + 80;
		binmode STDOUT;
		print pack("V8", 0xfeedfacf, 0x100000c, 0, 1, 1, 152, 0, 0);
		print pack("V2a16Q<Q<Q<Q<V4", 0x19, 152, "", 0, length($strings), $offset, length($strings), 7, 7, 1, 0);
		print pack("a16a16Q<Q<V8", "__cstring", "__TEXT", 0, length($strings), $offset, 0, 0, 0, $flags, 0, 0, 0);
		print $strings, $code;
	' "$1" "$2" "$3" "${4:-2}" > "$5"
}
make_object "$source_a" unchanged CODE_A 2 "$tmp/a.o"
make_object "$source_b" unchanged CODE_A 2 "$tmp/b.o"
if cmp -s "$tmp/a.o" "$tmp/b.o"; then exit 1; fi
perl "$normaliser" "$tmp/a.o" "$source_a" require-source > "$tmp/a.normalised"
perl "$normaliser" "$tmp/b.o" "$source_b" require-source > "$tmp/b.normalised"
cmp "$tmp/a.normalised" "$tmp/b.normalised"
[[ $(wc -c < "$tmp/a.o") == "$(wc -c < "$tmp/a.normalised")" ]]
# Unrelated strings, code and embedded filename suffixes still differ.
for kind in diagnostic code suffix; do
	case $kind in
		diagnostic) make_object "$source_b" changed CODE_A 2 "$tmp/changed.o" ;;
		code) make_object "$source_b" unchanged CODE_B 2 "$tmp/changed.o" ;;
		suffix) make_object "x$source_b" unchanged CODE_A 2 "$tmp/changed.o" ;;
	esac
	perl "$normaliser" "$tmp/changed.o" "$source_b" > "$tmp/changed.normalised"
	if cmp -s "$tmp/a.normalised" "$tmp/changed.normalised"; then
		echo "runtime normalisation hid $kind changes" >&2; exit 1
	fi
done
if perl "$normaliser" "$tmp/changed.o" "$source_b" require-source > "$tmp/missing" 2> "$tmp/missing.log"; then exit 1; fi
rg -q 'source string missing' "$tmp/missing.log"
# A matching path outside the C-string section cannot be canonicalised.
make_object other unchanged "$source_b" 2 "$tmp/code-path.o"
perl "$normaliser" "$tmp/code-path.o" "$source_b" > "$tmp/code-path.normalised"
cmp "$tmp/code-path.o" "$tmp/code-path.normalised"
# Wrong section types, malformed ranges and invalid objects fail closed.
make_object "$source_b" unchanged CODE_A 0 "$tmp/wrong-type.o"
head -c 40 "$tmp/b.o" > "$tmp/truncated.o"
cp "$tmp/b.o" "$tmp/bad-range.o"
perl -e 'open my $f, "+<", $ARGV[0] or die $!; binmode $f; seek $f, 152, 0; print $f pack("V", 0xffffffff)' "$tmp/bad-range.o"
for bad in wrong-type truncated bad-range; do
	if perl "$normaliser" "$tmp/$bad.o" "$source_b" require-source > "$tmp/bad" 2> "$tmp/$bad.log"; then
		echo "malformed $bad runtime object accepted" >&2; exit 1
	fi
done
ar_tool=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
mkdir -p "$tmp/cache-a/runtime-static/1234abcd" "$tmp/cache-b/runtime-static/9876fedc"
"$ar_tool" rcS "$tmp/cache-a/runtime-static/1234abcd/libmeh_runtime.a" "$tmp/a.o" "$tmp/code-path.o"
"$ar_tool" rcS "$tmp/cache-b/runtime-static/9876fedc/libmeh_runtime.a" "$tmp/b.o" "$tmp/code-path.o"
for variant in a b; do
	bash "$root/scripts/runtime-object-hashes.sh" "$tmp/cache-$variant" "$ar_tool" "$tmp/$variant" "$tmp/cache"
done
cmp "$tmp/a.runtime-normalised-sha256" "$tmp/b.runtime-normalised-sha256"
[[ $(wc -l < "$tmp/a.runtime-normalised-sha256") -eq 2 ]]
if cmp -s "$tmp/a.runtime-sha256" "$tmp/b.runtime-sha256"; then exit 1; fi
bash "$root/scripts/runtime-object-hashes.sh" "$tmp/cache-a" "$ar_tool" "$tmp/repeat" "$tmp/cache"
cmp "$tmp/a.runtime-sha256" "$tmp/repeat.runtime-sha256"
if bash "$root/scripts/runtime-object-hashes.sh" "$tmp/cache-a" "$ar_tool" "$tmp/wrong-source" "$tmp/wrong" > "$tmp/wrong.log" 2>&1; then exit 1; fi
rg -q 'source string missing' "$tmp/wrong.log"
cp "$tmp/cache-a/runtime-static/1234abcd/libmeh_runtime.a" "$tmp/cache-a/runtime-static/1234abcd/extra.a"
if bash "$root/scripts/runtime-object-hashes.sh" "$tmp/cache-a" "$ar_tool" "$tmp/extra" > "$tmp/extra.log" 2>&1; then exit 1; fi
rg -q 'exactly one static runtime archive' "$tmp/extra.log"
printf 'runtime identity: only the exact wrapper filename cache key is canonicalised; other differences and malformed objects are rejected\n'
