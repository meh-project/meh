#!/bin/sh
# Proves self-hosted static-library builds never resolve or execute llvm-ar or llvm-nm.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-${1:-$ROOT/mehc/mehc}}
[ "$#" -le 1 ] || { echo "usage: $0 [path/to/mehc]" >&2; exit 2; }
[ -x "$MEH" ] || { echo "ar static library: mehc not found at $MEH" >&2; exit 1; }
command -v taskpolicy >/dev/null 2>&1 || { echo "ar static library: taskpolicy is required" >&2; exit 1; }

WORK=$(mktemp -d /tmp/meh-ar-static.XXXXXX)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
LLVM_BIN=""
for candidate in "${MEH_LLVM_PREFIX:-}/bin" /opt/homebrew/opt/llvm/bin /usr/local/opt/llvm/bin
do
	[ -x "$candidate/opt" ] && { LLVM_BIN=$candidate; break; }
done
[ -n "$LLVM_BIN" ] || { echo "ar static library: opt not found" >&2; exit 1; }
mkdir -p "$WORK/llvm/bin" "$WORK/project"
for tool in clang clang++ opt llc llvm-strip llvm-extract
do
	[ -x "$LLVM_BIN/$tool" ] || { echo "ar static library: missing $tool" >&2; exit 1; }
	ln -s "$LLVM_BIN/$tool" "$WORK/llvm/bin/$tool"
done
for tool in ld64.lld ld.lld lld-link wasm-ld
do
	path=$(command -v "$tool" 2>/dev/null || true)
	[ -n "$path" ] && ln -s "$path" "$WORK/llvm/bin/$tool"
done
cat >"$WORK/llvm/bin/llvm-ar" <<'EOF'
#!/bin/sh
echo "llvm-ar must not be called by a self-hosted static-library build" >&2
exit 99
EOF
chmod +x "$WORK/llvm/bin/llvm-ar"

cat >"$WORK/llvm/bin/llvm-nm" <<'EOF'
#!/bin/sh
echo "llvm-nm must not be resolved or executed" >&2
printf 'called\n' >> "$MEH_NM_PROBES"
exit 99
EOF
chmod +x "$WORK/llvm/bin/llvm-nm"
export MEH_NM_PROBES="$WORK/nm-probes"

cat >"$WORK/project/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("local/ar-static")
	l = p.StaticLibrary("sample")
	l.Source("sample.meh")
	mehk.AddProject(p)
}
EOF
cat >"$WORK/project/sample.meh" <<'EOF'
fn helper(n:int64) int64 { ret n + 1 }
fn Add(a:int64, b:int64) int64 { ret a + b }
EOF

cat >"$WORK/consumer.c" <<'EOF'
#include "sample.h"
int main(void) { return sample_Add(2, 5) != 7; }
EOF

MEH_LLVM_PREFIX="$WORK/llvm" MEH_CACHE_DIR="$WORK/cache" \
	taskpolicy -m 4096 "$MEH" build "$WORK/project" --force --workers 1 >"$WORK/build.log" 2>&1 || {
		cat "$WORK/build.log" >&2
		echo "ar static library: build failed" >&2
		exit 1
	}

[ -f "$WORK/project/libsample.a" ] || { echo "ar static library: archive missing" >&2; exit 1; }
[ -f "$WORK/project/sample.h" ] || { echo "ar static library: header missing" >&2; exit 1; }
members=$(llvm-ar t "$WORK/project/libsample.a")
[ "$members" = "Add.o" ] || { echo "ar static library: unexpected archive members: $members" >&2; exit 1; }
grep -q 'sample_add' "$WORK/project/sample.h" || { echo "ar static library: exported declaration missing" >&2; exit 1; }
! grep -Eq 'helper|coro|retain' "$WORK/project/sample.h" || { echo "ar static library: unrelated declaration leaked" >&2; exit 1; }
llvm-ar t "$WORK/project/libsample.a" >/dev/null
ar -t "$WORK/project/libsample.a" >/dev/null
"$LLVM_BIN/clang" -I"$WORK/project" "$WORK/consumer.c" "$WORK/project/libsample.a" -o "$WORK/consumer"
taskpolicy -m 4096 "$WORK/consumer"
[ ! -e "$MEH_NM_PROBES" ] || { echo "ar static library: llvm-nm was invoked" >&2; exit 1; }
echo "ar static library: ok"
