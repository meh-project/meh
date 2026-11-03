#!/bin/sh
# Exercises the gzip and tar stdlib modules against fixtures produced by the
# system gzip/tar: gunzip at several compression levels, parseTar/extractTar/
# extractTgz with modes, a symlink and a pax long name, and traversal
# rejection. The Meh program (verify.meh) does the verification; this script
# checks the on-disk file modes and compares gzip output with the reference.
set -eu

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MEH="${MEH:-${1:-$ROOT/mehc/mehc}}"
[ "$#" -le 1 ] || {
	echo "usage: $0 [path/to/mehc]" >&2
	exit 2
}
[ -x "$MEH" ] || {
	echo "error: mehc not found or not executable at $MEH" >&2
	exit 1
}

# Keep direct test runs independent of the ambient Homebrew PATH. Recent
# Homebrew releases may expose LLVM only through a versioned opt prefix.
if [ -z "${MEH_LLVM_PREFIX:-}" ]; then
	for candidate in \
		/opt/homebrew/opt/llvm \
		/opt/homebrew/opt/llvm@23 \
		/usr/local/opt/llvm \
		/usr/local/opt/llvm@23
	do
		if [ -x "$candidate/bin/llc" ]; then
			MEH_LLVM_PREFIX="$candidate"
			break
		fi
	done
fi
export MEH_LLVM_PREFIX
if [ -n "$MEH_LLVM_PREFIX" ]; then
	[ -x "$MEH_LLVM_PREFIX/bin/clang" ] && CC="$MEH_LLVM_PREFIX/bin/clang"
	[ -x "$MEH_LLVM_PREFIX/bin/clang++" ] && CXX="$MEH_LLVM_PREFIX/bin/clang++"
	export CC CXX
fi
WORK="$(mktemp -d /tmp/meh-gzip-tar-test.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
"$ROOT/tests/meh-test/build.sh" "$MEH" "$WORK/meh-test"

# Source data: a nested project tree with an executable, a symlink and a file
# whose name exceeds the 100-byte ustar limit (so bsdtar emits a pax header).
mkdir -p "$WORK/src/proj/bin" "$WORK/src/proj/docs" "$WORK/src/deep"
printf 'hello from a file\n' > "$WORK/src/proj/docs/a.txt"
printf '#!/bin/sh\necho hi\n' > "$WORK/src/proj/bin/run.sh"
chmod 755 "$WORK/src/proj/bin/run.sh"
printf 'repeated repeated repeated\n' > "$WORK/src/proj/repeated.txt"
ln -s run.sh "$WORK/src/proj/bin/runlink"
LONG="$(printf 'x%.0s' $(seq 1 120)).txt"
printf 'long name file\n' > "$WORK/src/deep/$LONG"

# A repetitive plain text, so the Meh encoder has something to shrink.
for i in $(seq 1 200); do
	printf 'The quick brown fox jumps over the lazy dog. '
done > "$WORK/plain.txt"
printf '\n' >> "$WORK/plain.txt"

# A .tar, a .tgz (with the proj/ prefix to strip), and gzip files of the
# plain text at several compression levels.
(cd "$WORK/src" && tar -cf "$WORK/plain.tar" proj deep)
gzip -c "$WORK/plain.tar" > "$WORK/plain.tgz"
for level in 1 6 9; do
	gzip -$level -c "$WORK/plain.txt" > "$WORK/plain.$level.gz"
done

# Tars with a traversal entry and escaping symlink targets.
"$WORK/meh-test" tar-fixtures "$WORK"

OUT="$WORK/out"

MEH_TEST_PLAIN="$WORK/plain.txt" \
MEH_TEST_GZ="$WORK/plain.9.gz" \
MEH_TEST_TAR="$WORK/plain.tar" \
MEH_TEST_TGZ="$WORK/plain.tgz" \
MEH_TEST_OUT="$OUT" \
MEH_TEST_STRIP=1 \
MEH_TEST_EVIL="$WORK/evil.tar" \
MEH_TEST_ESCAPE_ABS="$WORK/escape-abs.tar" \
MEH_TEST_ESCAPE_REL="$WORK/escape-rel.tar" \
	MEH_TEST_REGRESSION="$ROOT/stdlib/strings/split_join.meh" \
	MEH_TEST_REGRESSION_OUT="$WORK/split_join.meh.gz" \
"$MEH" test "$(dirname "$0")/verify.meh"

# Modes the Meh program cannot report: the extracted script must be
# executable and the symlink must point at it.
test -x "$OUT/bin/run.sh"
[ "$(readlink "$OUT/bin/runlink")" = "run.sh" ]

# gunzip must agree with the reference tool on every level.
for level in 1 6 9; do
	gzip -cd "$WORK/plain.$level.gz" > "$WORK/reference.$level"
	cmp "$WORK/reference.$level" "$WORK/plain.txt"
done

# The Meh encoder's output must be decodable by the system gzip. verify.meh
# wrote it next to the plain file.
gzip -cd "$WORK/plain.txt.meh.gz" | cmp - "$WORK/plain.txt"
gzip -t "$WORK/plain.txt.distance.meh.gz"
gzip -t "$WORK/split_join.meh.gz"

echo "gzip/tar shell checks ok"
