#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_amd64_mld_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s)" = Darwin ] || exit 0
/usr/bin/arch -x86_64 /usr/bin/true
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-darwin-amd64-mld.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'AMD64 mld test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
mkdir -p "$work/provider" "$work/client" "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in cc gcc clang clang++ c++ ld as ar strip codesign xcrun opt llc llvm-as llvm-link llvm-ar llvm-strip; do
	ln -s blocked "$work/deny/bin/$name"
done
cat > "$work/provider/mehkfile" <<'MEH'
@inc mehk

fn targets()
{
	p = mehk.Project("example.test/pure-link")
	library = p.SharedLibrary("answer")
	library.Source("answer.meh")
	mehk.AddProject(p)
}
MEH
cat > "$work/provider/answer.meh" <<'MEH'
@mod answer
mut Value:int64 = 35
fn Answer() int64 { ret Value + 7 }
MEH
cat > "$work/client/main.meh" <<'MEH'
@dynlib "../provider/libanswer.dylib"
extern fn Answer() int64
fn main() int64 { ret Answer() }
MEH
unset MEH_BACKEND
build() {
	PATH="$work/deny/bin" CC="$work/deny/bin/cc" CXX="$work/deny/bin/c++" \
		MEH_LLVM_PREFIX="$work/deny" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache" \
		"$compiler" build --stdlib "$root/stdlib" --target darwin/x86_64 --runtime none --linker mld \
		--sysroot "$sdk" "$@"
}
library="$work/provider/libanswer.dylib"
build "$work/provider" -o "$library"
/usr/bin/codesign --verify "$library"
for strip in always never; do
	output="$work/client/$strip"
	build "$work/client/main.meh" --strip "$strip" -o "$output"
	result=0
	/usr/bin/arch -x86_64 "$output" || result=$?
	test "$result" -eq 42
	/usr/bin/codesign --verify "$output"
	/usr/bin/otool -L "$output" | grep -Fq '@rpath/libanswer.dylib'
done
test ! -s "$work/denied.log"
printf 'Intel macOS in-process dylib and executable links passed under Rosetta\n'
