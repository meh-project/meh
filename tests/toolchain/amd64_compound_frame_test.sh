#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_compound_frame_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-compound-frame.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_CALLABLE_ABI=closed MEH_EXTERNAL_TOOLS=deny MEH_CACHE_DIR="$work/cache"

# The frame is full. Fixed local operands need no additional temporary slot.
{
	printf 'fn combine(a:int64,b:int64) int64 { if a == 0 { ret b }; ret a + b }\n'
	printf 'fn Update() int64 {\n'
	index=0
	while [ "$index" -lt 30 ]; do
		printf '\tvalue%s:int64 = %s\n' "$index" "$index"
		index=$((index+1))
	done
} > "$work/prefix"

build() {
	MEH_AMD64_PIPELINE=$1 "$compiler" build "$work/main.meh" --stdlib "$stdlib" \
		--target linux/amd64 --runtime none --force -o "$work/result.o" > "$work/build.log" 2>&1
}
for statement in 'value29 += value28' 'value29 *= (value28)' 'value29 <<= value28' \
	'value29 >>= 65' 'if value29 <= (value28) { ret 0 }'; do
	cat "$work/prefix" > "$work/main.meh"
	printf '\t%s\n\tret value29\n}\n' "$statement" >> "$work/main.meh"
	if build legacy || ! grep -Fq 'expression exceeds the scalar frame bound' "$work/build.log"; then
		cat "$work/build.log" >&2
		exit 1
	fi
	for pipeline in local registers; do
		build "$pipeline" || { cat "$work/build.log" >&2; exit 1; }
		test -s "$work/result.o"
	done
done
printf '%s\n' 'AMD64 direct integer operands fit a full scalar frame'

# Direct placement leaves only the alignment word at a full call-chain bound.
sed '/value2[5-9]:/d' "$work/prefix" > "$work/main.meh"
printf '\tret combine(value24, value23)\n}\n' >> "$work/main.meh"
if build legacy || ! grep -Fq 'generated call chain exceeds the scalar stack bound' "$work/build.log"; then
	cat "$work/build.log" >&2
	exit 1
fi
for pipeline in local registers; do
	build "$pipeline" || { cat "$work/build.log" >&2; exit 1; }
	test -s "$work/result.o"
done
printf '%s\n' 'AMD64 direct integer arguments fit a full scalar call chain'
