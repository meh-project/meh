#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-linker-discovery.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
cxx=$(sh "$root/scripts/llvm-tool.sh" clang++ "${CXX:-}")
"$cxx" -std=c++17 -I"${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/src/build" \
	"${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/src/build/toolchain.cpp" "${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/src/build/process.cpp" \
	"$root/tests/toolchain/native/linker_discovery_test.cpp" -o "$tmp/test"
mkdir -p "$tmp/prefix/bin" "$tmp/path" "$tmp/other"
fake()
{
	printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$2" > "$1"
	chmod 755 "$1"
}
fake "$tmp/prefix/bin/clang++-23" 'clang version 23.1.0'
fake "$tmp/prefix/bin/clang++-9" 'clang version 9.0.0'
fake "$tmp/path/clang++" 'clang version 22.1.0'
MEH_LLVM_PREFIX="$tmp/prefix" PATH="$tmp/path" "$tmp/test" clang++ '' host "$tmp/prefix/bin/clang++-23"
resolved=$(MEH_LLVM_PREFIX="$tmp/prefix" sh "$root/scripts/llvm-tool.sh" clang++)
[ "$resolved" = "$tmp/prefix/bin/clang++-23" ]
# Explicit PATH overrides win over the LLVM prefix and may be wrappers.
fake "$tmp/path/wrapper" 'clang version 23.1.0'
MEH_LLVM_PREFIX="$tmp/prefix" PATH="$tmp/path" "$tmp/test" clang++ wrapper host "$tmp/path/wrapper"
fake "$tmp/other/gcc" 'gcc version 15'
if "$tmp/test" clang++ "$tmp/other/gcc" host ignored >"$tmp/error" 2>&1; then exit 1; fi
	grep -q "error: missing or rejected" "$tmp/error"
for override in "$tmp/missing" "$tmp/other/nonexec"; do
	: > "$tmp/other/nonexec"
	if "$tmp/test" clang "$override" host ignored >"$tmp/error" 2>&1; then exit 1; fi
	grep -q "error: missing or rejected" "$tmp/error"
done
# The four drivers can share one executable; argv[0] must remain the driver.
for pair in 'ld.lld x86_64-unknown-linux-gnu' 'ld64.lld aarch64-apple-darwin' 'lld-link x86_64-unknown-windows-msvc' 'wasm-ld wasm32-unknown-wasi'; do
	set -- $pair
	name=$1
	target=$2
	case "$name" in ld.lld) version='LLD 23.1.0 (compatible with GNU linkers)' ;; *) version='LLD 23.1.0' ;; esac
	fake "$tmp/other/driver" "$version"
	ln -s "$tmp/other/driver" "$tmp/prefix/bin/$name"
	MEH_LLVM_PREFIX="$tmp/prefix" "$tmp/test" linker '' "$target" "$tmp/prefix/bin/$name"
	MEH_LLVM_PREFIX="$tmp/prefix" sh "$root/scripts/llvm-tool.sh" "$name" '' "$target" > "$tmp/resolved"
	[ "$(cat "$tmp/resolved")" = "$tmp/prefix/bin/$name" ]
done
# Generic lld and rejected overrides must never reach an executable fallback.
printf '#!/bin/sh\ntouch "%s"\nexit 1\n' "$tmp/forbidden" > "$tmp/other/lld"
chmod 755 "$tmp/other/lld"
if "$tmp/test" linker "$tmp/other/lld" x86_64-unknown-linux-gnu ignored >"$tmp/error" 2>&1; then exit 1; fi
	grep -q "error: missing or rejected" "$tmp/error"
[ ! -e "$tmp/forbidden" ]
if "$tmp/test" linker "$tmp/prefix/bin/wasm-ld" aarch64-apple-darwin ignored >"$tmp/error" 2>&1; then exit 1; fi
	grep -q "error: missing or rejected" "$tmp/error"
# A unique LLVM tool name isolates PATH tests from host installations.
fake "$tmp/path/llvm-meh-discovery-23" 'LLVM version 23'
MEH_LLVM_PREFIX="$tmp/empty" PATH="$tmp/path" "$tmp/test" llvm-meh-discovery '' host "$tmp/path/llvm-meh-discovery-23"
# Code-generation tools must support the reserved x86-64 stack register.
for name in opt llc; do
	for version in 22.1.0 23.0.0; do
		fake "$tmp/other/$name" "LLVM version $version"
		if "$tmp/test" "$name" "$tmp/other/$name" host ignored >"$tmp/error" 2>&1; then exit 1; fi
		if sh "$root/scripts/llvm-tool.sh" "$name" "$tmp/other/$name" >"$tmp/error" 2>&1; then exit 1; fi
		grep -q 'LLVM 23.1 or newer' "$tmp/error"
	done
	fake "$tmp/other/$name" 'Homebrew LLVM version 23.1.0'
	"$tmp/test" "$name" "$tmp/other/$name" host "$tmp/other/$name"
	sh "$root/scripts/llvm-tool.sh" "$name" "$tmp/other/$name" >"$tmp/resolved"
	[ "$(cat "$tmp/resolved")" = "$tmp/other/$name" ]
done
echo 'linker_discovery_test: ok'
