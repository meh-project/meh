#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
tmp=$(mktemp -d /tmp/meh-feedback-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Feedback cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
opt=$(sh "$root/scripts/llvm-tool.sh" opt)
real_bin=${opt%/*}
mkdir -p "$tmp/prefix/bin" "$tmp/source"
for tool in "$real_bin"/*; do
	case "${tool##*/}" in llvm-dis|llvm-as) ;; *) ln -s "$tool" "$tmp/prefix/bin/${tool##*/}" ;; esac
done
for name in llvm-dis llvm-as; do
	cat > "$tmp/prefix/bin/$name" <<'TOOL'
#!/bin/sh
printf '%s\n' "${0##*/}" >> "$MEH_FEEDBACK_CALLS"
exec "$MEH_FEEDBACK_REAL_BIN/${0##*/}" "$@"
TOOL
	chmod +x "$tmp/prefix/bin/$name"
done
cat > "$tmp/source/main.meh" <<'MEH'
fn worker() { ret }
fn main() { co worker() }
MEH
limit=$(command -v gtimeout || command -v timeout)
export MEH_FEEDBACK_CALLS="$tmp/calls" MEH_FEEDBACK_REAL_BIN="$real_bin"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
unset MEH_LEAK
build() {
	MEH_BACKEND=llvm MEH_LLVM_PREFIX="$tmp/prefix" MEH_LLVM_SHARDS=1 MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --opt debug --strip never -o "$tmp/program" > "$tmp/$1.log" 2>&1 || { cat "$tmp/$1.log" >&2; exit 1; }
	MEHPROCS=1 "$limit" -k 2 10 "$tmp/program"
}
for generation in original changed; do
	if [ "$generation" = changed ]; then printf '\n# Changed feedback assembler generation\n' >> "$tmp/prefix/bin/llvm-as"; fi
	rm -f "$tmp/calls"
	build "$generation-cold"
	grep -Fxq llvm-dis "$tmp/calls"
	grep -Fxq llvm-as "$tmp/calls"
	grep -Fq "$tmp/source/main.meh -> $tmp/program: compiling" "$tmp/$generation-cold.log" || { printf 'feedback tool change reused an earlier image\n' >&2; exit 1; }
	rm "$tmp/calls"
	build "$generation-warm"
	grep -Fq "BUILD $tmp/program: up to date (cached)" "$tmp/$generation-warm.log" || { cat "$tmp/$generation-warm.log" >&2; printf 'unchanged feedback tools prevented warm reuse\n' >&2; exit 1; }
	[ ! -e "$tmp/calls" ]
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'LLVM feedback cache: repair tools execute, invalidate and permit unchanged warm reuse\n'
