#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
case $(uname -s):$(uname -m) in Darwin:arm64) ;; *) echo 'native tool selection: requires Darwin/arm64'; exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-native-tools.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'native tool test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
mkdir "$tmp/project" "$tmp/tool paths"
cat > "$tmp/project/main.meh" <<'EOF'
extern fn fromC() int64
extern fn fromCpp() int64
extern fn fromObjc() int64
extern fn fromObjcpp() int64
fn main() { println(fromC() + fromCpp() + fromObjc() + fromObjcpp()) }
EOF
printf '#include <stdint.h>\nint64_t fromC(void) { return 1; }\n' > "$tmp/project/one.c"
printf '#include <stdint.h>\nextern "C" int64_t fromCpp(void) { return 2; }\n' > "$tmp/project/two.cpp"
printf '#include <stdint.h>\nint64_t fromObjc(void) { return 4; }\n' > "$tmp/project/four.m"
printf '#include <stdint.h>\nextern "C" int64_t fromObjcpp(void) { return 8; }\n' > "$tmp/project/eight.mm"
cat > "$tmp/tool paths/c-wrapper" <<'EOF'
#!/bin/sh
printf 'c\n' >> "$MEH_TOOL_LOG"
exec /usr/bin/clang "$@"
EOF
cat > "$tmp/tool paths/cxx-wrapper" <<'EOF'
#!/bin/sh
printf 'cxx\n' >> "$MEH_TOOL_LOG"
exec /usr/bin/clang++ "$@"
EOF
cat > "$tmp/tool paths/arbitrary-linker" <<'EOF'
#!/bin/sh
printf 'link\n' >> "$MEH_TOOL_LOG"
exec /usr/bin/ld "$@"
EOF
chmod +x "$tmp/tool paths/"*
export MEH_TOOL_LOG="$tmp/tools.log"
build() {
	if ! "$compiler" build "$tmp/project" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/program" --strip never "$@" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		exit 1
	fi
	test "$("$tmp/program")" = 15
}
# Flag overrides win over invalid environment settings; spaces are one argv.
CC="$tmp/missing-c" CXX="$tmp/missing-cxx" build --cc "$tmp/tool paths/c-wrapper" --cxx "$tmp/tool paths/cxx-wrapper" --linker "$tmp/tool paths/arbitrary-linker"
test "$(grep -c '^c$' "$MEH_TOOL_LOG")" = 2
test "$(grep -c '^cxx$' "$MEH_TOOL_LOG")" = 2
grep -q '^link$' "$MEH_TOOL_LOG"
# Environment names resolve through PATH. Arbitrary wrappers may consult
# untracked tools or inputs, so unchanged builds must invoke them again.
: > "$MEH_TOOL_LOG"
PATH="$tmp/tool paths:$PATH" CC=c-wrapper CXX=cxx-wrapper build --linker arbitrary-linker
: > "$MEH_TOOL_LOG"
PATH="$tmp/tool paths:$PATH" CC=c-wrapper CXX=cxx-wrapper build --linker arbitrary-linker
test "$(grep -c '^c$' "$MEH_TOOL_LOG")" = 2
test "$(grep -c '^cxx$' "$MEH_TOOL_LOG")" = 2
grep -q '^link$' "$MEH_TOOL_LOG"
# A change to the selected linker contents invalidates the warm cache.
printf '\n# changed identity\n' >> "$tmp/tool paths/arbitrary-linker"
PATH="$tmp/tool paths:$PATH" CC=c-wrapper CXX=cxx-wrapper build --linker arbitrary-linker
grep -q '^link$' "$MEH_TOOL_LOG"
# Foreign compiler changes also invalidate only builds which use them.
: > "$MEH_TOOL_LOG"
printf '\n# changed identity\n' >> "$tmp/tool paths/c-wrapper"
PATH="$tmp/tool paths:$PATH" CC=c-wrapper CXX=cxx-wrapper build --linker arbitrary-linker
grep -q '^c$' "$MEH_TOOL_LOG"
# Pure Meh must ignore foreign compilers, even explicit missing selections.
printf 'fn main() { println(42) }\n' > "$tmp/pure.meh"
CC="$tmp/missing-c" CXX="$tmp/missing-cxx" "$compiler" build "$tmp/pure.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --cc "$tmp/missing-c" --cxx "$tmp/missing-cxx" --strip never -v -o "$tmp/pure" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
test "$("$tmp/pure")" = 42
grep -q -- '/usr/bin/ld -dynamic' "$tmp/build.log"
CC="$tmp/other-missing-c" CXX="$tmp/other-missing-cxx" "$compiler" build "$tmp/pure.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --cc "$tmp/other-missing-c" --cxx "$tmp/other-missing-cxx" --strip never -v -o "$tmp/pure" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
grep -q 'up to date (cached)' "$tmp/build.log"
if lld=$(sh "$root/scripts/llvm-tool.sh" ld64.lld 2>/dev/null); then
	"$compiler" build "$tmp/pure.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --linker "$lld" --strip never -o "$tmp/lld" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
	test "$("$tmp/lld")" = 42
fi
for option in cc cxx; do
	if "$compiler" build "$tmp/project" --stdlib "$root/stdlib" --static-runtime --static-stdlib --"$option" "$tmp/missing" -o "$tmp/failed" > "$tmp/error.log" 2>&1; then exit 1; fi
	grep -q 'missing or non-executable tool' "$tmp/error.log"
done
# Each foreign language resolves and fingerprints only its own compiler.
for language in c cxx; do
	mkdir "$tmp/$language-only"
	printf 'extern fn foreignValue() int64\nfn main() { println(foreignValue()) }\n' > "$tmp/$language-only/main.meh"
	case $language in
		c) printf '#include <stdint.h>\nint64_t foreignValue(void) { return 7; }\n' > "$tmp/$language-only/value.c"; selected=cc; unused=cxx; wrapper=c-wrapper ;;
		cxx) printf '#include <stdint.h>\nextern "C" int64_t foreignValue(void) { return 7; }\n' > "$tmp/$language-only/value.cpp"; selected=cxx; unused=cc; wrapper=cxx-wrapper ;;
	esac
	for repeat in first second; do
		: > "$MEH_TOOL_LOG"
		if ! "$compiler" build "$tmp/$language-only" --stdlib "$root/stdlib" --static-runtime --static-stdlib --"$selected" "$tmp/tool paths/$wrapper" --"$unused" "$tmp/$repeat-missing" --strip never -v -o "$tmp/$language-program" > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2
			exit 1
		fi
		test "$("$tmp/$language-program")" = 7
		if [ "$repeat" = second ]; then
			if grep -Fq "$tmp/$language-program: up to date (cached)" "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
			grep -q "^$language$" "$MEH_TOOL_LOG"
		fi
	done
done
# Selected compiler failures preserve diagnostics and never fall back.
cat > "$tmp/tool paths/broken-compiler" <<'EOF'
#!/bin/sh
echo 'selected compiler deliberately failed' >&2
exit 23
EOF
chmod +x "$tmp/tool paths/broken-compiler"
for option in cc cxx; do
	if "$compiler" build "$tmp/project" --stdlib "$root/stdlib" --static-runtime --static-stdlib --"$option" "$tmp/tool paths/broken-compiler" --strip never -o "$tmp/failed" > "$tmp/error.log" 2>&1; then exit 1; fi
	grep -q 'selected compiler deliberately failed' "$tmp/error.log"
	test ! -e "$tmp/failed"
done
# A tool returning success with an object instead of a linked image is rejected.
/usr/bin/clang -c "$tmp/project/one.c" -o "$tmp/relocatable.o"
export MEH_INCOMPATIBLE_OBJECT="$tmp/relocatable.o"
cat > "$tmp/tool paths/object-linker" <<'EOF'
#!/bin/sh
while [ "$#" -gt 0 ]; do
	if [ "$1" = -o ]; then shift; cp "$MEH_INCOMPATIBLE_OBJECT" "$1"; exit 0; fi
	shift
done
exit 1
EOF
chmod +x "$tmp/tool paths/object-linker"
if "$compiler" build "$tmp/pure.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --linker "$tmp/tool paths/object-linker" -o "$tmp/wrong-image" > "$tmp/error.log" 2>&1; then exit 1; fi
grep -q 'incompatible format' "$tmp/error.log"
test ! -e "$tmp/wrong-image"
# Explicit linker errors must survive, with no fallback and no output.
cat > "$tmp/tool paths/broken-linker" <<'EOF'
#!/bin/sh
echo 'selected linker deliberately failed' >&2
exit 19
EOF
chmod +x "$tmp/tool paths/broken-linker"
if "$compiler" build "$tmp/pure.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --linker "$tmp/tool paths/broken-linker" -o "$tmp/failed" > "$tmp/error.log" 2>&1; then exit 1; fi
grep -q 'selected linker deliberately failed' "$tmp/error.log"
test ! -e "$tmp/failed"
for selected in "$tmp/missing" "$tmp/nonexec"; do
	: > "$tmp/nonexec"
	if "$compiler" build "$tmp/pure.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --linker "$selected" -o "$tmp/failed" > "$tmp/error.log" 2>&1; then exit 1; fi
	grep -q 'missing or non-executable tool' "$tmp/error.log"
done
# A native link and its cache key must not resolve or invoke an LLVM compiler.
# Keep MC available while making any clang/clang++ probe fail visibly.
mkdir -p "$tmp/tool paths/llvm/bin"
export MEH_REAL_MC
MEH_REAL_MC=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
export MEH_REJECT_DRIVER_LOG="$tmp/rejected-driver.log"
cat > "$tmp/tool paths/llvm/bin/llvm-mc" <<'EOF'
#!/bin/sh
exec "$MEH_REAL_MC" "$@"
EOF
cat > "$tmp/tool paths/llvm/bin/clang" <<'EOF'
#!/bin/sh
printf 'unexpected LLVM compiler probe\n' >> "$MEH_REJECT_DRIVER_LOG"
exit 31
EOF
cp "$tmp/tool paths/llvm/bin/clang" "$tmp/tool paths/llvm/bin/clang++"
chmod +x "$tmp/tool paths/llvm/bin/"*
printf 'fn main() int64 { ret 0 }\n' > "$tmp/no-driver.meh"
for repeat in 1 2; do
	MEH_LLVM_PREFIX="$tmp/tool paths/llvm" "$compiler" build "$tmp/no-driver.meh" --stdlib "$root/stdlib" --runtime none --static-stdlib --strip never -o "$tmp/no-driver" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
	"$tmp/no-driver"
done
test ! -e "$MEH_REJECT_DRIVER_LOG"
cat > "$tmp/no-driver-asm.meh" <<'EOF'
@asm darwin/arm64 "no-driver.s"
extern fn asmValue() int64
fn main() int64 { ret asmValue() - 7 }
EOF
printf '.text\n.globl _asmValue\n_asmValue:\n mov x0,#7\n ret\n' > "$tmp/no-driver.s"
for repeat in 1 2; do
	MEH_LLVM_PREFIX="$tmp/tool paths/llvm" "$compiler" build "$tmp/no-driver-asm.meh" --stdlib "$root/stdlib" --runtime none --static-stdlib --strip never -o "$tmp/no-driver-asm" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
	"$tmp/no-driver-asm"
done
test ! -e "$MEH_REJECT_DRIVER_LOG"
echo 'native tool selection: ok'
