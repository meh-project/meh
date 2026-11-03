#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-shared-modes.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"

fail()
{
	echo "shared_meh_modes: $*" >&2
	exit 1
}

case "$(uname -s)" in
Darwin) suffix=dylib; shared_flag=-dynamiclib; symbol_prefix=_ ;;
Linux) suffix=so; shared_flag=-shared; symbol_prefix= ;;
*) echo "shared_meh_modes: unsupported test host"; exit 0 ;;
esac

compiler_dir=$(CDPATH= cd -- "$(dirname -- "$compiler")" && pwd)
library_dir=
for candidate in "$compiler_dir" "$compiler_dir/../lib"; do
	if [ -f "$candidate/libmeh_runtime.$suffix" ] && [ -f "$candidate/libmeh_std.$suffix" ]; then
		library_dir=$candidate
		break
	fi
done
[ -n "$library_dir" ] || fail "compiler has no installed shared Meh libraries"

mkdir -p "$tmp/shared" "$tmp/stdlib" "$tmp/embedded" "$tmp/bad-stdlib" "$tmp/bad-runtime" "$tmp/bad-version"
"$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" \
	-o "$tmp/shared/hello" --force >"$tmp/shared.log" 2>&1 || {
	cat "$tmp/shared.log" >&2
	fail "default build failed"
}
[ ! -e "$tmp/shared/libmeh_runtime.$suffix" ] || fail "default build rebuilt the runtime"
[ ! -e "$tmp/shared/libmeh_std.$suffix" ] || fail "default build rebuilt the standard library"
[ "$("$tmp/shared/hello")" = 'Meh.' ] || fail "default executable failed"
if [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ]; then
	otool -L "$tmp/shared/hello" | grep -Fq 'libmeh_std.dylib' || fail "default executable does not link the shared standard library"
	otool -l "$tmp/shared/hello" >"$tmp/shared/load-commands"
	grep -q 'cmd LC_DYLD_CHAINED_FIXUPS' "$tmp/shared/load-commands" || fail "default executable lacks chained fixups"
	if awk '/cmd LC_SEGMENT_64/ { segment = 1; next } segment && /segname/ { if ($2 == "__DATA") found = 1; segment = 0 } END { exit !found }' "$tmp/shared/load-commands"; then
		fail "default executable has a separate __DATA segment"
	fi
	[ "$(wc -c <"$tmp/shared/hello")" -lt 35000 ] || fail "default executable exceeds 35 KB"
	"$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" \
		--macos-version 15.0 -o "$tmp/shared/hello-macos15" --force >"$tmp/macos15.log" 2>&1 || {
		cat "$tmp/macos15.log" >&2
		fail "macOS 15 deployment target rejected installed libraries"
	}
	[ "$("$tmp/shared/hello-macos15")" = 'Meh.' ] || fail "macOS 15 deployment target executable failed"
	cat >"$tmp/shared/import.meh" <<'MEH'
@inc os
fn main() { value, found = os.Getenv("MEH_SHARED_MODE_TEST"); if found { println(value) } }
MEH
	"$compiler" build "$tmp/shared/import.meh" --stdlib "$root/stdlib" -o "$tmp/shared/import" \
		--cc "$tmp/missing-cc" --cxx "$tmp/missing-cxx" -v >"$tmp/import.log" 2>&1 || {
		cat "$tmp/import.log" >&2
		fail "shared standard-library import build failed"
	}
	nm -u "$tmp/shared/import" | grep -Fq '_mehfn.os.Getenv' || fail "standard-library function was not imported"
	[ "$(MEH_SHARED_MODE_TEST=shared "$tmp/shared/import")" = shared ] || fail "shared standard-library import failed"
	"$compiler" build "$tmp/shared/import.meh" --stdlib "$root/stdlib" -o "$tmp/shared/import" \
		--cc "$tmp/another-missing-cc" --cxx "$tmp/another-missing-cxx" -v >"$tmp/import-warm.log" 2>&1 || {
		cat "$tmp/import-warm.log" >&2
		fail "shared import validated unused foreign compilers"
	}
	grep -q 'up to date (cached)' "$tmp/import-warm.log" || fail "shared import did not reuse its executable cache"
	# Project-native units can call implementation symbols beyond the Meh call
	# graph, so their presence keeps native source collection conservative.
	mkdir "$tmp/project-native"
	cat >"$tmp/project-native/main.meh" <<'MEH'
@inc os
extern fn projectValue() int64
fn main() {
	value, found = os.Getenv("MEH_SHARED_MODE_TEST")
	if found { println("{} {}", value, projectValue()) }
}
MEH
	printf 'long projectValue(void) { return 42; }\n' >"$tmp/project-native/value.c"
	"$compiler" build "$tmp/project-native" --stdlib "$root/stdlib" -o "$tmp/project-native/program" \
		--cc /usr/bin/clang --cxx "$tmp/missing-cxx" >"$tmp/project-native.log" 2>&1 || {
		cat "$tmp/project-native.log" >&2
		fail "shared import discarded project-native sources"
	}
	[ "$(MEH_SHARED_MODE_TEST=shared "$tmp/project-native/program")" = 'shared 42' ] || fail "project-native executable failed"
	# A lexical stdlib prefix must not make project implementations provider-owned.
	# Use an exported provider symbol to expose accidental implementation removal.
	mkdir -p "$tmp/native-origin/project"
	cp -R "$root/stdlib" "$tmp/native-origin/stdlib"
	origin=$(CDPATH= cd -- "$tmp/native-origin" && pwd -P)
	cat >"$origin/project/main.meh" <<'MEH'
@mod project
@impl c signalNativeNext "custom.c"
extern fn signalNativeNext() int64
fn main() { println(signalNativeNext()) }
MEH
	printf 'long signalNativeNext(void) { return 42; }\n' >"$origin/project/custom.c"
	ln -s "$origin/project" "$origin/stdlib/project-link"
	cp -R "$origin/project" "$origin/stdlib/project-app"
	mkdir "$origin/stdlib/ffi_probe"
	cp "$origin/project/custom.c" "$origin/stdlib/ffi_probe/custom.c"
	cat >"$origin/stdlib/ffi_probe/ffi_probe.meh" <<'MEH'
@mod ffi_probe
@impl c signalNativeNext "custom.c"
extern fn signalNativeNext() int64
class NativeProbe { value:int64; fn read() int64 { ret signalNativeNext() + self.value } }
MEH
	cat >"$origin/import.meh" <<'MEH'
@inc ffi_probe
fn main() { probe = new ffi_probe.NativeProbe; println(probe.read()) }
MEH
	for source in "$origin/stdlib/../project/main.meh" "$origin/stdlib/project-link/main.meh" \
		"$origin/stdlib/project-app/main.meh" "$origin/import.meh"; do
		"$compiler" build "$source" --stdlib "$origin/stdlib" --cc /usr/bin/clang \
			-o "$origin/program" --force >"$origin/build.log" 2>&1 || {
			cat "$origin/build.log" >&2
			fail "project-native source origin build failed"
		}
		[ "$("$origin/program")" = 42 ] || fail "project-native source was mistaken for a stdlib implementation"
	done
fi
mkdir -p "$tmp/installed/bin" "$tmp/installed/lib"
cp "$tmp/shared/hello" "$tmp/installed/bin/hello"
cp "$library_dir/libmeh_runtime.$suffix" "$library_dir/libmeh_std.$suffix" "$tmp/installed/lib/"
[ "$("$tmp/installed/bin/hello")" = 'Meh.' ] || fail "installed layout could not load matched Meh libraries"

mkdir -p "$tmp/loader-libs" "$tmp/loader-path"
cp "$library_dir/libmeh_runtime.$suffix" "$library_dir/libmeh_std.$suffix" "$tmp/loader-libs/"
case "$(uname -s)" in
Darwin) DYLD_LIBRARY_PATH="$tmp/loader-libs" "$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" -o "$tmp/loader-path/hello" --force >"$tmp/loader-path.log" 2>&1 ;;
Linux) LD_LIBRARY_PATH="$tmp/loader-libs" "$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" -o "$tmp/loader-path/hello" --force >"$tmp/loader-path.log" 2>&1 ;;
esac || { cat "$tmp/loader-path.log" >&2; fail "loader-path build failed"; }
[ ! -e "$tmp/loader-path/libmeh_runtime.$suffix" ] || fail "loader-path build rebuilt the runtime"
[ "$("$tmp/loader-path/hello")" = 'Meh.' ] || fail "loader-path executable could not load shared libraries"

"$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" \
	--static-stdlib -o "$tmp/stdlib/hello" --force >"$tmp/stdlib.log" 2>&1 || {
	cat "$tmp/stdlib.log" >&2
	fail "embedded standard-library build failed"
}
[ ! -e "$tmp/stdlib/libmeh_runtime.$suffix" ] || fail "embedded standard-library build rebuilt the runtime"
[ ! -e "$tmp/stdlib/libmeh_std.$suffix" ] || fail "embedded standard library generated a shared library"
[ "$("$tmp/stdlib/hello")" = 'Meh.' ] || fail "embedded standard-library executable failed"

"$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" \
	--static-runtime --static-stdlib -o "$tmp/embedded/hello" --force >"$tmp/embedded.log" 2>&1 || {
	cat "$tmp/embedded.log" >&2
	fail "embedded Meh libraries build failed"
}
[ ! -e "$tmp/embedded/libmeh_runtime.$suffix" ] || fail "embedded runtime generated a shared library"
[ ! -e "$tmp/embedded/libmeh_std.$suffix" ] || fail "embedded standard library generated a shared library"
[ "$("$tmp/embedded/hello")" = 'Meh.' ] || fail "embedded executable failed"

if "$compiler" build "$root/examples/basics/hello.meh" --stdlib "$root/stdlib" \
	--static-runtime -o "$tmp/invalid" >"$tmp/invalid.log" 2>&1; then
	fail "accepted shared standard library with embedded runtime"
fi
grep -q 'shared standard library requires a shared Meh runtime' "$tmp/invalid.log" || fail "missing incompatible mode diagnostic"

cp "$tmp/shared/hello" "$tmp/bad-stdlib/hello"
cp "$library_dir/libmeh_runtime.$suffix" "$tmp/bad-stdlib/libmeh_runtime.$suffix"
cat >"$tmp/bad-stdlib.c" <<EOF
long abi(void) __asm__("${symbol_prefix}meh_std.MehStdABI");
long abi(void) { return 0; }
EOF
cc "$shared_flag" "$tmp/bad-stdlib.c" -o "$tmp/bad-stdlib/libmeh_std.$suffix" || fail "could not build ABI fixture"
if ("$tmp/bad-stdlib/hello" >"$tmp/bad-stdlib.log" 2>&1) 2>/dev/null; then
	fail "accepted mismatched standard-library ABI"
fi
grep -q 'incompatible Meh standard-library ABI' "$tmp/bad-stdlib.log" || fail "missing standard-library ABI diagnostic"

cp "$tmp/stdlib/hello" "$tmp/bad-runtime/hello"
cat >"$tmp/bad-runtime.c" <<EOF
#include <stdlib.h>
#ifndef RUNTIME_ABI
#define RUNTIME_ABI 0
#endif
long abi(void) __asm__("${symbol_prefix}mehfn.MehRuntimeABI");
long abi(void) { return RUNTIME_ABI; }
long compiler_abi(void) __asm__("${symbol_prefix}mehfn.MehCompilerABI");
long compiler_abi(void) { return 0; }
void bad(void) __asm__("${symbol_prefix}mehfn.runtimeAbort");
void bad(void) { abort(); }
void args(void) __asm__("${symbol_prefix}mehfn.runtimeSetArgs");
void args(void) {}
void env(void) __asm__("${symbol_prefix}mehfn.runtimeSetEnvironment");
void env(void) {}
void literal(void) __asm__("${symbol_prefix}mehfn.runtimeWriteLiteral");
void literal(void) {}
EOF
cc "$shared_flag" "$tmp/bad-runtime.c" -o "$tmp/bad-runtime/libmeh_runtime.$suffix" || fail "could not build runtime ABI fixture"
if ("$tmp/bad-runtime/hello" >"$tmp/bad-runtime.log" 2>&1) 2>/dev/null; then
	fail "accepted mismatched runtime ABI"
fi
grep -q 'incompatible Meh runtime ABI' "$tmp/bad-runtime.log" || fail "missing runtime ABI diagnostic"

cp "$tmp/stdlib/hello" "$tmp/bad-version/hello"
runtime_abi=$(awk '/^const MehRuntimeABIVersion:int64 = / { print $4 }' "$root/mehc/compiler/abi.meh")
case "$runtime_abi" in ''|*[!0-9]*) fail "could not determine runtime ABI version" ;; esac
cc "$shared_flag" "-DRUNTIME_ABI=$runtime_abi" "$tmp/bad-runtime.c" -o "$tmp/bad-version/libmeh_runtime.$suffix" || fail "could not build compiler-version fixture"
if ("$tmp/bad-version/hello" >"$tmp/bad-version.log" 2>&1) 2>/dev/null; then
	fail "accepted mismatched compiler version"
fi
grep -q 'incompatible Meh shared ABI in runtime' "$tmp/bad-version.log" || fail "missing shared ABI diagnostic"

echo "shared Meh modes: ok"
