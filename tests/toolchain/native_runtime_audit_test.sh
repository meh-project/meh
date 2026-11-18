#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-native-runtime.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "$seed"

fail()
{
	echo "native_runtime_audit: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
. "$root/scripts/bootstrap-lib.sh"
seed_args=$(meh_compiler_build_args "$seed")

if find "$root/stdlib/runtime" -maxdepth 1 -type f -name '*.c' | grep -q .; then
	fail "legacy runtime C source remains"
fi
if [ -e "$root/stdlib/embed_stdlib.meh" ]; then
	fail "obsolete stage2 stdlib embed manifest remains"
fi
if rg -q 'meh_runtime_profile_(start|stop)' "$root/mehc" "$root/stdlib"; then
	fail "stage2 sources reference obsolete C++ profiler wrappers"
fi
if rg -q 'callq[[:space:]]+_?gmtime_r$|bl[[:space:]]+_?gmtime_r$' \
	"$root/stdlib/runtime/asm"; then
	fail "runtime calendar assembly still references gmtime_r"
fi

command -v clang >/dev/null 2>&1 || fail "clang not found"
for target in x86_64 arm64
do
	source="$root/stdlib/runtime/asm/bridge_alias_linux_${target}.s"
	object="$tmp/bridge_alias_linux_${target}.o"
	clang --target="${target/arm64/aarch64}-unknown-linux-gnu" -c "$source" -o "$object" || fail "could not assemble Linux bridge ($target)"
	for symbol in \
		meh_alloc meh_alloc_bytes meh_retain meh_release \
		meh_chan_new meh_str_new meh_str_from_cstring meh_list_new \
		meh_map_new meh_map_set meh_map_get meh_map_delete meh_map_len \
		meh_map_iter meh_map_retain meh_map_release
	do
		object_symbols=$("$object_inspector" -g "$object") || exit 1
		if ! printf '%s\n' "$object_symbols" | grep -q "[[:space:]]$symbol$"
		then
			fail "Linux bridge ($target) does not export $symbol"
		fi
	done
	errno_source="$root/stdlib/runtime/asm/errno_alias_linux_${target}.s"
	errno_object="$tmp/errno_alias_linux_${target}.o"
	clang --target="${target/arm64/aarch64}-unknown-linux-gnu" -c "$errno_source" -o "$errno_object" || fail "could not assemble Linux errno alias ($target)"
	object_symbols=$("$object_inspector" -g "$errno_object") || exit 1
	if ! printf '%s\n' "$object_symbols" | grep -q '[[:space:]]meh_runtime_errno$'; then
		fail "Linux errno alias ($target) does not export meh_runtime_errno"
	fi
done

# Linux stack-growth handling must use the kernel signal ABI directly. A
# libc sigaction/signal/raise call here reintroduces a hidden runtime
# dependency and can deadlock or fail during stage-2 bootstrap.
if grep -Eq 'callq[[:space:]]+(sigaction|signal|raise)$|bl[[:space:]]+(sigaction|signal|raise)$' \
	"$root/stdlib/runtime/asm/context_linux_x86_64.s" \
	"$root/stdlib/runtime/asm/context_linux_arm64.s" \
	"$root/stdlib/runtime/asm/profile_linux_x86_64.s" \
	"$root/stdlib/runtime/asm/profile_linux_arm64.s"; then
	fail "Linux context assembly still calls libc signal functions"
fi
if grep -Eq 'callq[[:space:]]+setitimer$|bl[[:space:]]+setitimer$' \
	"$root/stdlib/runtime/asm/profile_linux_x86_64.s" \
	"$root/stdlib/runtime/asm/profile_linux_arm64.s"; then
	fail "Linux profiler assembly still calls libc setitimer"
fi
if ! grep -Eq 'callq[[:space:]]+pthread_create$|bl[[:space:]]+pthread_create$' \
	"$root/stdlib/runtime/asm/context_linux_x86_64.s" \
	"$root/stdlib/runtime/asm/context_linux_arm64.s"; then
	fail "Linux worker assembly must use pthread_create for valid libc TLS"
fi
if ! grep -Eq 'callq[[:space:]]+pthread_join$|bl[[:space:]]+pthread_join$' \
	"$root/stdlib/runtime/asm/context_linux_x86_64.s" \
	"$root/stdlib/runtime/asm/context_linux_arm64.s"; then
	fail "Linux worker assembly must use pthread_join"
fi
if grep -Eq 'callq[[:space:]]+_pthread_self$|bl[[:space:]]+_pthread_self$' \
	"$root/stdlib/runtime/asm/context_darwin_x86_64.s" \
	"$root/stdlib/runtime/asm/context_darwin_arm64.s"; then
	fail "Darwin worker assembly still calls pthread_self"
fi
if grep -Eq 'callq[[:space:]]+getrusage$|bl[[:space:]]+getrusage$' \
	"$root/stdlib/runtime/asm/context_freebsd_x86_64.s" \
	"$root/stdlib/runtime/asm/context_freebsd_arm64.s" \
	"$root/stdlib/runtime/asm/context_openbsd_x86_64.s" \
	"$root/stdlib/runtime/asm/context_openbsd_arm64.s" \
	"$root/stdlib/runtime/asm/context_netbsd_x86_64.s" \
	"$root/stdlib/runtime/asm/context_netbsd_arm64.s"; then
	fail "BSD context assembly still calls libc getrusage"
fi
if grep -Eq 'callq[[:space:]]+_?sysconf$|b[[:space:]]+_sysconf$' \
	"$root/stdlib/runtime/asm/context_darwin_x86_64.s" \
	"$root/stdlib/runtime/asm/context_darwin_arm64.s"; then
	fail "Darwin context assembly still calls libc sysconf"
fi
# Darwin sigaction supplies the signal trampoline required by the kernel.
if grep -Eq 'callq[[:space:]]+_?(sigaltstack|signal)$|bl[[:space:]]+_?(sigaltstack|signal)$' \
	"$root/stdlib/runtime/asm/context_darwin_x86_64.s" \
	"$root/stdlib/runtime/asm/context_darwin_arm64.s"; then
	fail "Darwin context assembly calls libc sigaltstack or signal"
fi
if grep -Eq 'callq[[:space:]]+_raise$|bl[[:space:]]+_raise$' \
	"$root/stdlib/runtime/asm/context_darwin_x86_64.s" \
	"$root/stdlib/runtime/asm/context_darwin_arm64.s"; then
	fail "Darwin context assembly still calls libc raise"
fi
if grep -Eq 'callq[[:space:]]+getpagesize$|bl[[:space:]]+getpagesize$' \
	"$root/stdlib/runtime/asm/context_freebsd_x86_64.s" \
	"$root/stdlib/runtime/asm/context_freebsd_arm64.s" \
	"$root/stdlib/runtime/asm/context_openbsd_x86_64.s" \
	"$root/stdlib/runtime/asm/context_openbsd_arm64.s" \
	"$root/stdlib/runtime/asm/context_netbsd_x86_64.s" \
	"$root/stdlib/runtime/asm/context_netbsd_arm64.s"; then
	fail "BSD context assembly still calls libc getpagesize"
fi
if grep -Eq 'callq[[:space:]]+_mprotect$|bl[[:space:]]+_mprotect$|b[[:space:]]+_mprotect$' \
	"$root/stdlib/runtime/asm/context_darwin_x86_64.s" \
	"$root/stdlib/runtime/asm/context_darwin_arm64.s"; then
	fail "Darwin context assembly still calls libc mprotect"
fi

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build $seed_args "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/seed-stage2" --force >"$tmp/seed-build.log" 2>&1 || {
	cat "$tmp/seed-build.log" >&2
	fail "could not build seed stage2"
}

# Build one further generation before
# inspecting the image, so this audit actually covers the Meh self-hosted
# emitter and its runtime boundary.
env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
	MEH_CACHE_DIR="$tmp/self-cache" "$tmp/seed-stage2" build --static-runtime --static-stdlib "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/self-build.log" 2>&1 || {
	cat "$tmp/self-build.log" >&2
	fail "could not build self-hosted stage2"
}

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
	MEH_CACHE_DIR="$tmp/size-ir-cache" "$tmp/stage2" emit-ir \
	--stdlib "$root/stdlib" "$root/examples/basics/strings.meh" -O size -o "$tmp/size.ll" --force \
	>/dev/null 2>&1 || fail "stage2 could not emit size-optimised IR"
grep -Eq '^attributes #[0-9]+ = \{[^}]*optsize' "$tmp/size.ll" \
	|| fail "stage2 size IR is missing the optsize function attribute"

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
	MEH_CACHE_DIR="$tmp/app-cache" "$tmp/stage2" build --static-runtime --static-stdlib \
	--stdlib "$root/stdlib" "$root/examples/basics/strings.meh" -o "$tmp/program" -O size --strip=never --force \
	--verbose >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "stage2 native build failed"
}

object_symbols=$("$object_inspector" -g "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq 'meh_(runtime_raw_(alloc|free)|policy_)'; then
	"$object_inspector" -g "$tmp/stage2" >&2
	fail "stage2 compiler still contains transitional C++ runtime symbols"
fi

if command -v otool >/dev/null 2>&1; then
	if otool -L "$tmp/stage2" | grep -Eq 'lib(c\+\+|stdc\+\+)'; then
		otool -L "$tmp/stage2" >&2
		fail "stage2 compiler still depends on a C++ standard library"
	fi
elif command -v readelf >/dev/null 2>&1; then
	if readelf -d "$tmp/stage2" | grep -Eq 'lib(c\+\+|stdc\+\+)'; then
		readelf -d "$tmp/stage2" >&2
		fail "stage2 compiler still depends on a C++ standard library"
	fi
fi

if grep -Eq 'compiling runtime|meh_runtime\.(cpp|o)|libmeh_runtime' "$tmp/build.log"; then
	cat "$tmp/build.log" >&2
	fail "stage2 native build used the transitional C++ runtime"
fi

object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?(strlen|bzero|exit|getpagesize)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on host string, memory, page-size or exit implementations"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?(gmtime_r|localtime_r)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on libc calendar conversion"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])___error$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on the libc errno accessor"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?(sigaltstack|signal)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on unsupported libc signal setup"
fi

# Compiler-generated output must use the Meh syscall writer. Keeping stdio
# out of the stage-2 image also avoids libc buffering across raw process exit.
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?(printf|fprintf)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on libc stdio output"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?(malloc|free)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on compatibility allocator aliases"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?(environ|setenv|unsetenv)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on libc environment access"
fi
# A stage-2 binary may use the host C ABI for platform services, but it must
# not accidentally acquire the C++ ABI or standard library through a native
# source, linker-driver default, or bridge object.
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(__cxa_|__gxx_personality|_ZSt|_ZNSt|_Unwind_)'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on the C++ ABI"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?os_unfair_lock_(lock|unlock)$'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on the seed lock ABI"
fi
object_symbols=$("$object_inspector" -u "$tmp/stage2") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?os_sync_(wait_on_address|wake_by_address_)'; then
	"$object_inspector" -u "$tmp/stage2" >&2
	fail "stage2 compiler still depends on the seed condition ABI"
fi

object_symbols=$("$object_inspector" -u "$tmp/program") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?getrusage$'; then
	"$object_inspector" -u "$tmp/program" >&2
	fail "stage2 native build used the libc getrusage wrapper"
fi
# The executable also contains private implementation symbols. Audit only
# unresolved symbols crossing the image boundary: private mehfn.* definitions
# are an internal compiler/runtime ABI and are not an external linkage leak.
object_symbols=$("$object_inspector" -u "$tmp/program") || exit 1
if printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?meh(fn\.|_(tls|syscall|current|crc32|profile))'; then
	"$object_inspector" "$tmp/program" >&2
	fail "stage2 native build retained unresolved internal runtime symbols"
fi

echo "native runtime: Meh and assembly only"
