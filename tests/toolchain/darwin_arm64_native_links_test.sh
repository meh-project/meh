#!/bin/sh
set -eu

compiler=${1:?compiler path required}
stdlib=${2:?standard-library path required}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-native-links.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
timeout=$(command -v timeout || command -v gtimeout)

fail()
{
	echo "darwin_arm64_native_links_test: $*" >&2
	exit 1
}

mkdir -p "$tmp/imported/native" "$tmp/project" "$tmp/objc" "$tmp/missing"
cat > "$tmp/imported/native/native.meh" <<'EOF'
@mod native
@link darwin z framework CoreFoundation
@link linux DoesNotExistLibrary framework DoesNotExistFramework
extern fn CFAbsoluteTimeGetCurrent() float64
extern fn compressBound(length:uint64) uint64
extern fn nativeReachable() int64
@impl c nativeReachable "reachable.c"
fn Available() bool { ret CFAbsoluteTimeGetCurrent() > 0.0 and compressBound(uint64(100)) >= uint64(100) and nativeReachable() == 17 }
EOF
cat > "$tmp/imported/native/reachable.c" <<'EOF'
#include <stdint.h>
int64_t nativeReachable(void) { return 17; }
int64_t nativeUnused(void) { return 99; }
EOF

cat > "$tmp/imported/main.meh" <<'EOF'
@inc ./native
@link darwin z framework CoreFoundation
fn main()
{
	if !native.Available() { exit(1) }
	println("native links ok")
}
EOF
cat > "$tmp/project/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	project = mehk.Project("example.com/direct/native-links")
	b = project.Binary("linked")
	b.Source("main.meh")
	b.Framework("CoreFoundation")
	b.Framework("CoreFoundation")
	b.Framework("Foundation")
	mehk.AddProject(project)
}
EOF
cat > "$tmp/project/main.meh" <<'EOF'
extern fn CFAbsoluteTimeGetCurrent() float64
extern fn foundationValue() int64
@impl objc foundationValue "foundation.m"
fn main()
{
	if CFAbsoluteTimeGetCurrent() <= 0.0 { exit(1) }
	if foundationValue() != 10 { exit(2) }
	println("native links ok")
}
EOF
cat > "$tmp/project/foundation.m" <<'EOF'
#import <Foundation/Foundation.h>
#include <stdint.h>
int64_t foundationValue(void) {
	@autoreleasepool { return [@10 longLongValue]; }
}
EOF
cat > "$tmp/objc/main.meh" <<'EOF'
extern fn explicitObjc() int64
extern fn explicitObjcpp() int64
extern fn siblingObjc() int64
extern fn siblingObjcpp() int64
@impl objc explicitObjc "explicit.m"
@impl objcpp explicitObjcpp "explicit.mm"
fn main()
{
	if explicitObjc() + explicitObjcpp() + siblingObjc() + siblingObjcpp() != 12 { exit(1) }
	println("native links ok")
}
EOF
cat > "$tmp/objc/explicit.m" <<'EOF'
#include <objc/runtime.h>
#include <stdint.h>
int64_t explicitObjc(void) { return sel_registerName("description") != 0 ? 1 : 0; }
EOF
cat > "$tmp/objc/explicit.mm" <<'EOF'
#include <objc/runtime.h>
#include <stdint.h>
#include <string>
extern "C" int64_t explicitObjcpp(void) {
	std::string value = "objc++";
	return value == "objc++" && sel_registerName("description") != 0 ? 2 : 0;
}
EOF
cat > "$tmp/objc/sibling.m" <<'EOF'
#include <stdint.h>
int64_t siblingObjc(void) { return 4; }
EOF
cat > "$tmp/objc/sibling.mm" <<'EOF'
#include <stdint.h>
#include <vector>
extern "C" int64_t siblingObjcpp(void) { return static_cast<int64_t>(std::vector<int>{5}.front()); }
EOF
cat > "$tmp/missing/main.meh" <<'EOF'
@link darwin framework DoesNotExistFramework
fn main() {}
EOF
printf 'native links ok\n' > "$tmp/expected"

for backend in llvm darwin-arm64
do
	for fixture in imported project objc
	do
		source="$tmp/$fixture/main.meh"
		if [ "$fixture" = project ]; then source="$tmp/project"; fi
		MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
			"$timeout" -k 5 90 "$compiler" build "$source" -o "$tmp/$fixture-$backend" --stdlib "$stdlib" \
			--static-runtime --static-stdlib --force -v > "$tmp/$fixture-$backend.log" 2>&1 || {
			cat "$tmp/$fixture-$backend.log" >&2; fail "$backend could not build $fixture"
		}
		# Count flags on the final link command, excluding dependency builds.
		awk 'index($0, " -o ") { line=$0 } END { print line }' \
			"$tmp/$fixture-$backend.log" > "$tmp/link"
		dead_strip=$(awk '{ for (i=1; i<=NF; i++) if ($i == "-Wl,-dead_strip" || $i == "-dead_strip") n++ } END { print n+0 }' "$tmp/link")
		[ "$dead_strip" -eq 1 ] || { cat "$tmp/$fixture-$backend.log" >&2; fail "$backend final executable link did not contain exactly one -dead_strip"; }
		frameworks=$(awk '{ for (i=1; i<NF; i++) if ($i == "-framework" && $(i+1) == "CoreFoundation") n++ } END { print n+0 }' "$tmp/link")
		if [ "$fixture" != objc ]; then
			[ "$frameworks" -eq 1 ] || { cat "$tmp/$fixture-$backend.log" >&2; fail 'framework flags were missing or duplicated'; }
		fi
		if [ "$fixture" = objc ] || [ "$fixture" = project ]; then
			objc=$(awk '{ for (i=1; i<=NF; i++) if ($i == "-lobjc") n++ } END { print n+0 }' "$tmp/link")
			[ "$objc" -eq 1 ] || { cat "$tmp/$fixture-$backend.log" >&2; fail 'Objective-C runtime flag was missing or duplicated'; }
		fi
		if [ "$fixture" = objc ]; then
			grep -Fq -- '-x objective-c ' "$tmp/$fixture-$backend.log" || fail 'Objective-C compiler invocation missing'
			grep -Fq -- '-x objective-c++ ' "$tmp/$fixture-$backend.log" || fail 'Objective-C++ compiler invocation missing'
			if [ "$backend" = darwin-arm64 ]; then
				if grep -Eq '(^|/)(llvm-mc|opt|llc) ' "$tmp/$fixture-$backend.log"; then
					cat "$tmp/$fixture-$backend.log" >&2
					fail 'direct fixture invoked LLVM code generation'
				fi
			fi
		fi
		if grep -Fq DoesNotExist "$tmp/link"; then fail 'foreign-OS directive reached the linker'; fi
		if [ "$fixture" = imported ]; then
			libraries=$(awk '{ for (i=1; i<=NF; i++) if ($i == "-lz") n++ } END { print n+0 }' "$tmp/link")
			[ "$libraries" -eq 1 ] || fail 'imported library flags were missing or duplicated'
		fi
		"$timeout" -k 2 10 "$tmp/$fixture-$backend" > "$tmp/$fixture-$backend.stdout" 2> "$tmp/$fixture-$backend.stderr" || {
			cat "$tmp/$fixture-$backend.stderr" >&2; fail "$backend $fixture execution failed"
		}
		cmp "$tmp/expected" "$tmp/$fixture-$backend.stdout" || fail "$backend $fixture stdout differs"
		if [ "$fixture" = imported ]; then
			nm "$tmp/$fixture-$backend" > "$tmp/$fixture-$backend.symbols" || fail "$backend imported executable symbol inspection failed"
			if grep -q nativeUnused "$tmp/$fixture-$backend.symbols"; then fail "$backend retained unreachable native code"; fi
		fi
		[ ! -s "$tmp/$fixture-$backend.stderr" ] || fail "$backend $fixture wrote stderr"
	done
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
		"$timeout" -k 5 60 "$compiler" build "$tmp/missing/main.meh" -o "$tmp/missing-$backend" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --force > "$tmp/missing-$backend.log" 2>&1
	rc=$?
	set -e
	[ "$rc" -eq 1 ] && [ ! -e "$tmp/missing-$backend" ] && \
		grep -Fq DoesNotExistFramework "$tmp/missing-$backend.log" || {
		cat "$tmp/missing-$backend.log" >&2; fail "$backend missing framework did not fail promptly"
	}
done
for fixture in imported project objc
do
	for stream in stdout stderr
	do
		cmp "$tmp/$fixture-llvm.$stream" "$tmp/$fixture-darwin-arm64.$stream" || fail "$fixture $stream differs between backends"
	done
done
echo 'darwin_arm64_native_links_test: ok'
