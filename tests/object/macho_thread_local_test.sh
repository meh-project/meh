#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_thread_local_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-macho-thread-local.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Thread-local artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
sdk=$(xcrun --sdk macosx --show-sdk-path)
cat > "$tmp/state.c" <<'C'
#include <stdint.h>
static __thread unsigned long zero[4];
__thread unsigned long initial __attribute__((aligned(64))) = 37;
static __thread unsigned char large[129] __attribute__((aligned(128)));
static unsigned long unrelated_bss[7];
static unsigned long unrelated_data[3] = {11, 19, 23};
int tls_initial(void) {
	return initial == 37 && zero[0] == 0 && zero[3] == 0 && large[128] == 0
		&& ((uintptr_t)large - (uintptr_t)&initial) % 128 == 0
		&& unrelated_bss[6] == 0 && unrelated_data[2] == 23;
}
void tls_set(unsigned long value) { initial = value; zero[0] = value + 1; zero[3] = value + 2; large[128] = (unsigned char)value; }
int tls_check(unsigned long value) { return initial == value && zero[0] == value + 1 && zero[3] == value + 2 && large[128] == (unsigned char)value; }
C
cat > "$tmp/client.c" <<'C'
extern __thread unsigned long initial;
unsigned long *tls_address(void) { return &initial; }
C
# Match the hand-written runtime's local descriptor and zero-fill template.
cat > "$tmp/local.s" <<'ASM'
.text
.p2align 2
.globl _asm_address
_asm_address:
 stp x29, x30, [sp, #-16]!
 adrp x0, _local_state@TLVPPAGE
 ldr x0, [x0, _local_state@TLVPPAGEOFF]
 ldr x9, [x0]
 blr x9
 ldp x29, x30, [sp], #16
 ret
.tbss _local_state$tlv$init, 32, 3
.section __DATA,__thread_vars,thread_local_variables
.p2align 3
_local_state:
 .quad __tlv_bootstrap
 .quad 0
 .quad _local_state$tlv$init
.subsections_via_symbols
ASM
for name in state client; do
	/usr/bin/clang -target arm64-apple-macos15 -O0 -fno-unwind-tables -fno-asynchronous-unwind-tables -c "$tmp/$name.c" -o "$tmp/$name.o"
done
sed 's/= 37/= 0/; s/initial == 37/initial == 0/' "$tmp/state.c" > "$tmp/zero-state.c"
/usr/bin/clang -target arm64-apple-macos15 -O0 -fno-unwind-tables -fno-asynchronous-unwind-tables -c "$tmp/zero-state.c" -o "$tmp/zero-state.o"
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/local.s" -o "$tmp/local.o"
cat > "$tmp/main.c" <<'C'
int tls_initial(void), tls_check(unsigned long);
void tls_set(unsigned long);
unsigned long *tls_address(void);
int main(void) { if (!tls_initial()) return 1; tls_set(42); return !tls_check(42) || *tls_address() != 42; }
C
/usr/bin/clang -target arm64-apple-macos15 -fno-unwind-tables -fno-asynchronous-unwind-tables -c "$tmp/main.c" -o "$tmp/main.o"
sed 's/\.quad 0/.quad 1/' "$tmp/local.s" > "$tmp/bad-key.s"
sed 's/\.quad _local_state\$tlv\$init/.quad _asm_address/' "$tmp/local.s" > "$tmp/bad-template.s"
sed '/\.quad _local_state\$tlv\$init/d' "$tmp/local.s" > "$tmp/bad-size.s"
sed '/^_local_state:$/i\
.globl _local_state\
.weak_definition _local_state' "$tmp/local.s" > "$tmp/bad-weak.s"
sed 's/_local_state@/_asm_address@/g' "$tmp/local.s" > "$tmp/bad-target.s"
for name in bad-key bad-template bad-size bad-weak bad-target; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
cat > "$tmp/probe.c" <<'C'
#include <dlfcn.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
enum { workers = 8 };
static int (*initial)(void), (*check)(unsigned long);
static void (*set)(unsigned long);
static unsigned long *(*address)(void), *(*local_address)(void);
static atomic_int ready, failed;
static void *worker(void *arg) {
	unsigned long value = (uintptr_t)arg + 100;
	if (!initial() || (local_address && (*local_address() != 0 || local_address()[3] != 0))) atomic_store(&failed, 1);
	set(value);
	if (local_address) local_address()[3] = value;
	atomic_fetch_add(&ready, 1);
	while (atomic_load(&ready) != workers) sched_yield();
	for (int i = 0; i < 1000; ++i)
		if (!check(value) || *address() != value || (local_address && local_address()[3] != value)) atomic_store(&failed, 1);
	return 0;
}
int main(int argc, char **argv) {
	if (argc != 3) return 1;
	void *provider = dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL);
	if (!provider) { fprintf(stderr, "%s\n", dlerror()); return 2; }
	void *client = dlopen(argv[2], RTLD_NOW | RTLD_LOCAL);
	if (!client) { fprintf(stderr, "%s\n", dlerror()); return 3; }
	initial = dlsym(provider, "tls_initial"); set = dlsym(provider, "tls_set"); check = dlsym(provider, "tls_check");
	address = dlsym(client, "tls_address"); local_address = dlsym(provider, "asm_address");
	if (!initial || !set || !check || !address || !initial()) return 4;
	if (provider == client && !local_address) return 8;
	set(99);
	pthread_t threads[workers];
	for (uintptr_t i = 0; i < workers; ++i) if (pthread_create(&threads[i], 0, worker, (void *)i)) return 5;
	for (int i = 0; i < workers; ++i) if (pthread_join(threads[i], 0)) return 6;
	if (atomic_load(&failed) || !check(99) || *address() != 99) return 7;
	return 0;
}
C
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache"
mld=${MEH_TEST_MLD:-$tmp/mld}

check_tls_images()
{
	architecture=$1
	dir=$2
	shift 2
	for linker in apple meh; do
		tool=/usr/bin/ld; if [ "$linker" = meh ]; then tool="$mld"; fi
		combined="$dir/combined.$linker.$mode.dylib"
		zero="$dir/zero.$linker.$mode.dylib"
		provider="$dir/provider.$linker.$mode.dylib"
		client="$dir/client.$linker.$mode.dylib"
		"$tool" -arch "$architecture" -dylib -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$combined" -install_name "$combined" "$dir/state.o" "$dir/client.o" "$dir/local.o" -lSystem
		"$tool" -arch "$architecture" -dylib -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$zero" -install_name "$zero" "$dir/zero-state.o" "$dir/client.o" "$dir/local.o" -lSystem
		"$tool" -arch "$architecture" -dylib -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$provider" -install_name "$provider" "$dir/state.o" -lSystem
		"$tool" -arch "$architecture" -dylib -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$client" -install_name "$client" "$dir/client.o" "$provider" -lSystem
		program="$dir/program.$linker.$mode"
		"$tool" -arch "$architecture" -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$program" "$dir/main.o" "$dir/state.o" "$dir/client.o" -lSystem
		for image in "$combined" "$zero" "$provider" "$client" "$program"; do
			xcrun dyld_info -validate_only "$image" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
			/usr/bin/codesign -s - -f "$image"
			xcrun dyld_info -exports "$image" > "$tmp/exports"
			case "$image" in *client.*|*program.*) ;; *) awk '$2 == "_initial" && /per-thread/ { found=1 } END { exit !found }' "$tmp/exports" ;; esac
		done
		/usr/bin/arch "-$architecture" "$program"
		/usr/bin/arch "-$architecture" "$dir/probe" "$combined" "$combined"
		/usr/bin/arch "-$architecture" "$dir/probe" "$zero" "$zero"
		/usr/bin/arch "-$architecture" "$dir/probe" "$provider" "$client"
		printf 'thread-local: %s %s %s %s passed\n' "$architecture" "${backend:-direct}" "$mode" "$linker"
	done
	for linker in apple meh; do
		tool=/usr/bin/ld; other=meh
		if [ "$linker" = meh ]; then tool="$mld"; other=apple; fi
		provider="$dir/provider.$other.$mode.dylib"
		client="$dir/cross.$linker.$mode.dylib"
		"$tool" -arch "$architecture" -dylib -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$client" -install_name "$client" "$dir/client.o" "$provider" -lSystem
		/usr/bin/codesign -s - -f "$client"
		/usr/bin/arch "-$architecture" "$dir/probe" "$provider" "$client"
	done
}

if /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
	mkdir "$tmp/intel"
	cat > "$tmp/local.c" <<'C'
static __thread unsigned long local[4];
unsigned long *asm_address(void) { return local; }
C
	for name in state zero-state client local main; do
		/usr/bin/clang -target x86_64-apple-macos15 -O0 -fno-unwind-tables -fno-asynchronous-unwind-tables -c "$tmp/$name.c" -o "$tmp/intel/$name.o"
	done
	/usr/bin/clang -target x86_64-apple-macos15 -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/intel/probe"
fi
backends="native llvm"
if [ -n "${MEH_TEST_MLD:-}" ]; then backends=prebuilt; fi
for backend in $backends; do
	if [ -z "${MEH_TEST_MLD:-}" ]; then
		selection=$backend; if [ "$selection" = native ]; then selection=; fi
		MEH_BACKEND="$selection" "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always --force -o "$mld" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
	fi
	for mode in full live; do
		set --; if [ "$mode" = live ]; then set -- -dead_strip; fi
		for name in bad-key bad-template bad-size bad-weak bad-target; do
			if "$mld" -arch arm64 -dylib -platform_version macos 15.0 15.0 -syslibroot "$sdk" "$@" -o "$tmp/rejected.dylib" "$tmp/$name.o" -lSystem > "$tmp/rejection" 2>&1; then
				printf 'Invalid TLS object accepted: %s\n' "$name" >&2; exit 1
			fi
			case "$name" in
				bad-key) message='descriptor key must be zero' ;;
				bad-template) message='offset must reference its storage template' ;;
				bad-size) message='invalid thread-local descriptor array' ;;
				bad-weak) message='weak thread-local definitions are not yet supported' ;;
				bad-target) message='TLVP relocation requires a thread-local descriptor' ;;
			esac
			grep -F "$message" "$tmp/rejection" > /dev/null || { cat "$tmp/rejection" >&2; exit 1; }
		done
		check_tls_images arm64 "$tmp" "$@"
		if [ -d "$tmp/intel" ]; then check_tls_images x86_64 "$tmp/intel" "$@"; fi
	done
done
printf 'Mach-O thread-local controls passed\n'
