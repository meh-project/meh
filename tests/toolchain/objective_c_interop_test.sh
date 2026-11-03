#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mehc=${MEHC:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-objc.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$tmp/cache"

verbose="-v"
primary="$tmp/project"
if [ "${MEH_STAGE1:-}" = 1 ]; then
	verbose=""
	primary="$tmp/project/main.meh"
fi

mkdir -p "$tmp/project"
cat >"$tmp/project/main.meh" <<'EOF'
extern fn explicitObjc() int64
extern fn explicitObjcpp() int64
extern fn siblingObjc() int64
extern fn siblingObjcpp() int64

@impl objc explicitObjc "explicit.m"
@impl objcpp explicitObjcpp "explicit.mm"

fn main()
{
	println(explicitObjc() + explicitObjcpp() + siblingObjc() + siblingObjcpp())
}
EOF
cat >"$tmp/project/explicit.m" <<'EOF'
#include <objc/runtime.h>
#include <stdint.h>
int64_t explicitObjc(void) { return sel_registerName("description") != 0 ? 1 : 0; }
EOF
cat >"$tmp/project/explicit.mm" <<'EOF'
#include <objc/runtime.h>
#include <stdint.h>
#include <string>
extern "C" int64_t explicitObjcpp(void) {
	std::string value = "objc++";
	return value == "objc++" && sel_registerName("description") != 0 ? 2 : 0;
}
EOF
cat >"$tmp/project/sibling.m" <<'EOF'
#include <stdint.h>
int64_t siblingObjc(void) { return 4; }
EOF
cat >"$tmp/project/sibling.mm" <<'EOF'
#include <stdint.h>
#include <vector>
extern "C" int64_t siblingObjcpp(void) { return static_cast<int64_t>(std::vector<int>{5}.front()); }
EOF

if [ "$(uname -s)" != Darwin ]; then
	if "$mehc" build "$tmp/project/main.meh" --stdlib "$root/stdlib" -o "$tmp/project/out" --force >"$tmp/reject.log" 2>&1; then
		echo "objective_c_interop: Objective-C unexpectedly built on a non-macOS host" >&2
		exit 1
	fi
	grep -q 'require a macOS compiler host' "$tmp/reject.log"
	test ! -e "$tmp/project/out"
	printf '%s\n' 'Objective-C non-macOS rejection: ok'
	exit 0
fi

if ! "$mehc" build "$primary" --stdlib "$root/stdlib" $verbose -o "$tmp/project/out" --force >"$tmp/build.log" 2>&1; then
	cat "$tmp/build.log" >&2
	exit 1
fi
if [ "$verbose" = "-v" ]; then
	grep -q -- '-x objective-c' "$tmp/build.log"
	grep -q -- '-x objective-c++' "$tmp/build.log"
	grep -q -- '-lobjc' "$tmp/build.log"
fi
test "$("$tmp/project/out")" = 12

if [ "${MEH_STAGE1:-}" = 1 ]; then
	printf '%s\n' 'Stage1 Objective-C and Objective-C++ interop: ok'
	exit 0
fi

mkdir -p "$tmp/foundation"
cat >"$tmp/foundation/mehkfile" <<'EOF'
@inc mehk

project:mehk.Project

fn targets()
{
	project = mehk.Project("example.com/objc/foundation")
	b = project.Binary("foundation")
	b.Source("main.meh")
	b.Framework("Foundation")
	mehk.AddProject(project)
}
EOF
cat >"$tmp/foundation/main.meh" <<'EOF'
extern fn foundationValue() int64

@impl objc foundationValue "foundation.m"

fn main() { println(foundationValue()) }
EOF
cat >"$tmp/foundation/foundation.m" <<'EOF'
#import <Foundation/Foundation.h>
#include <stdint.h>
int64_t foundationValue(void) { return NSFoundationVersionNumber > 0 ? 10 : 0; }
EOF
if ! "$mehc" build "$tmp/foundation" --stdlib "$root/stdlib" -v --force >"$tmp/foundation.log" 2>&1; then
	cat "$tmp/foundation.log" >&2
	exit 1
fi
grep -q -- '-framework Foundation' "$tmp/foundation.log"
test "$($tmp/foundation/foundation)" = 10

mkdir -p "$tmp/libraries"
cat >"$tmp/libraries/mehkfile" <<'EOF'
@inc mehk

project:mehk.Project

fn targets()
{
	project = mehk.Project("example.com/objc/libraries")
	static = project.StaticLibrary("objc")
	static.Source("library.meh")
	shared = project.SharedLibrary("objcshared")
	shared.Source("library.meh")
	mehk.AddProject(project)
}
EOF
cat >"$tmp/libraries/library.meh" <<'EOF'
extern fn objcLibraryValue() int64

@impl objc objcLibraryValue "library.m"

fn LibraryValue() int64 { ret objcLibraryValue() }
EOF
cat >"$tmp/libraries/library.m" <<'EOF'
#include <objc/runtime.h>
#include <stdint.h>
int64_t objcLibraryValue(void) { return sel_registerName("description") != 0 ? 11 : 0; }
EOF
if ! "$mehc" build "$tmp/libraries" --stdlib "$root/stdlib" -v --force >"$tmp/libraries.log" 2>&1; then
	cat "$tmp/libraries.log" >&2
	exit 1
fi
test -f "$tmp/libraries/libobjc.a"
case "$(uname -s)" in
Darwin) sharedLibrary=libobjcshared.dylib ;;
*) sharedLibrary=libobjcshared.so ;;
esac
test -f "$tmp/libraries/$sharedLibrary"
grep -q -- '-lobjc' "$tmp/libraries.log"

printf '%s\n' 'Objective-C and Objective-C++ interop: ok'
