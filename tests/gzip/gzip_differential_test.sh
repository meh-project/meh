#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-${1:-$ROOT/mehc/mehc}}
[ "$#" -le 1 ] || { echo "usage: $0 [path/to/mehc]" >&2; exit 2; }
[ -x "$MEH" ] || { echo "error: mehc not found at $MEH" >&2; exit 1; }

CORE_BACKENDS=${MEH_GZIP_CORE_BACKENDS:-selected}
case "$CORE_BACKENDS" in
	selected|native|llvm|'native llvm'|'llvm native') ;;
	*) echo 'error: MEH_GZIP_CORE_BACKENDS must select native, llvm, or both' >&2; exit 2 ;;
esac
BASE=$(mktemp -d /tmp/meh-gzip-differential.XXXXXX)
trap 'rm -rf "$BASE"' EXIT

run_core() {
	"$ROOT/tests/meh-test/build.sh" "$MEH" "$WORK/meh-test" || return 1
	"$WORK/meh-test" gzip-fixtures "$WORK" || return 1

	# Each core row has its own subshell, so fixture paths stay row-local.
	export MEH_GZIP_PLAIN="$WORK/plain" MEH_GZIP_ZLIB="$WORK/zlib" \
		MEH_GZIP_GZIP="$WORK/gzip" MEH_GZIP_OUT="$WORK/out" \
		MEH_GZIP_RAW_BAD="$WORK/raw-bad" MEH_GZIP_ZLIB_BAD="$WORK/zlib-bad" \
		MEH_GZIP_GZIP_BAD="$WORK/gzip-bad"
	"$MEH" build "$ROOT/tests/gzip/differential.meh" -o "$WORK/test" --force >/dev/null || return 1
	"$WORK/test" >/dev/null || return 1

	"$WORK/meh-test" gzip-verify "$WORK" || return 1

	"$MEH" build "$ROOT/tests/gzip/codec_regressions.meh" -o "$WORK/codec-regressions" --force >/dev/null || return 1
	"$WORK/codec-regressions" || return 1
	"$WORK/codec-regressions" bounds || return 1

	"$MEH" build "$ROOT/tests/gzip/huffman_secondary.meh" -o "$WORK/huffman-secondary" --force >/dev/null || return 1
	"$WORK/huffman-secondary" "$WORK/huffman-secondary.gz" "$WORK/huffman-secondary.expected" || return 1
	gzip -t "$WORK/huffman-secondary.gz" || return 1
	gzip -cd "$WORK/huffman-secondary.gz" > "$WORK/huffman-secondary.decoded" || return 1
	cmp "$WORK/huffman-secondary.decoded" "$WORK/huffman-secondary.expected" || return 1

	"$MEH" build "$ROOT/tests/gzip/stream_tables.meh" -o "$WORK/stream-tables" --force >/dev/null || return 1
	"$WORK/stream-tables" || return 1

	for file in "$WORK"/out/*.gz; do
		gzip -cd "$file" > "$WORK/decoded" || return 1
		name=${file##*/}
		name=${name%.gz}
		cmp "$WORK/decoded" "$WORK/plain/$name" || return 1
	done
}

# Preserve inherited backend selection for existing callers. Matrix callers run
# both core rows here, then share the helpers' own backend/coroutine matrices.
for backend in $CORE_BACKENDS; do
	(
		case "$backend" in
			native) MEH_BACKEND=; export MEH_BACKEND ;;
			llvm) MEH_BACKEND=llvm; export MEH_BACKEND ;;
		esac
		WORK="$BASE/$backend"
		mkdir -p "$WORK" || exit 1
		run_core || { echo "gzip core [$backend] failed" >&2; exit 1; }
	) || exit 1
	printf 'gzip core [%s] passed\n' "$backend"
done

for helper in quick_match match_length match_insert inflate_copy stream_short_copy; do
	bash "$ROOT/tests/gzip/${helper}_test.sh" "$MEH" || {
		echo "gzip helper [$helper] failed" >&2
		exit 1
	}
done

echo "gzip differential tests ok"
