#!/bin/sh
set -eu
linker=${1:?usage: macho_lazy_load_test.sh MLD}
case "$linker" in /*) ;; *) linker="$PWD/$linker" ;; esac
[ "$(uname -s)" = Darwin ] || exit 0
sdk=$(xcrun --show-sdk-path)
sdk_version=$(xcrun --show-sdk-version)
[ "${sdk_version%%.*}" -ge 27 ] || exit 0
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-macho-lazy.XXXXXX")
trap 'status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-0}" = 0 ]; then rm -rf "$work"; else printf "Lazy-link artefacts: %s\n" "$work" >&2; fi' EXIT
trap 'exit 1' HUP INT TERM
cat > "$work/provider.c" <<'SRC'
int first(int a, int b, int c, int d, int e, int f, double n)
{
	return a + b + c + d + e + f + (int)n;
}

int second(void) { return 23; }
SRC
cat > "$work/framework.c" <<'SRC'
int third(void) { return 37; }
SRC
cat > "$work/main.c" <<'SRC'
#include <mach-o/dyld.h>
#include <string.h>

extern int first(int, int, int, int, int, int, double);
extern int second(void);
extern int third(void);

static int present(const char *suffix)
{
	for (unsigned i = 0; i < _dyld_image_count(); ++i) {
		const char *name = _dyld_get_image_name(i);
		if (name && strstr(name, suffix)) return 1;
	}
	return 0;
}

int main(int argc, char **argv)
{
	(void)argv;
	if (present("/liblazy.dylib") || present("/Later.framework/Later")) return 1;
	if (argc > 1 && second() != 23) return 5;
	if (first(1, 2, 3, 4, 5, 6, 7.0) != 28 || second() != 23) return 2;
	if (!present("/liblazy.dylib") || present("/Later.framework/Later")) return 3;
	if (third() != 37 || !present("/Later.framework/Later")) return 4;
	return first(4, 3, 2, 1, 0, -1, 3.0) != 12;
}
SRC
cat > "$work/address.c" <<'SRC'
extern int second(void);
int (*volatile pointer)(void) = second;
int main(void) { return pointer() != 23; }
SRC
for cpu in arm64 x86_64; do
	dir="$work/$cpu"
	mkdir -p "$dir/Later.framework"
	xcrun clang -arch "$cpu" -mmacosx-version-min=15.0 -dynamiclib "$work/provider.c" \
		-Wl,-install_name,@loader_path/liblazy.dylib -o "$dir/liblazy.dylib"
	xcrun clang -arch "$cpu" -mmacosx-version-min=15.0 -dynamiclib "$work/framework.c" \
		-Wl,-install_name,@loader_path/Later.framework/Later -o "$dir/Later.framework/Later"
	for source in main address; do
		xcrun clang -arch "$cpu" -mmacosx-version-min=15.0 -fno-unwind-tables -fno-asynchronous-unwind-tables \
			-c "$work/$source.c" -o "$dir/$source.o"
	done
	set -- -arch "$cpu" -platform_version macos 27.0 "$sdk_version" -syslibroot "$sdk" \
		"$dir/main.o" -lSystem -F "$dir" -lazy_library "$dir/liblazy.dylib" -lazy_framework Later
	xcrun ld "$@" -o "$dir/apple"
	runtime=false
	if arch "-$cpu" "$dir/apple" integer-first > "$dir/runtime.log" 2>&1; then runtime=true
	elif [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 27 ] && arch "-$cpu" /usr/bin/true; then
		cat "$dir/runtime.log" >&2
		exit 1
	fi
	for mode in full stripped stripped-deps; do
		(
			if [ "$mode" != full ]; then set -- "$@" -dead_strip; fi
			if [ "$mode" = stripped-deps ]; then set -- "$@" -dead_strip_dylibs; fi
			"$linker" "$@" -adhoc_codesign -o "$dir/$mode"
		)
		xcrun dyld_info -dependents -lazy_load -validate_only "$dir/$mode"
		xcrun dyld_info -dependents -lazy_load "$dir/$mode" > "$dir/$mode.info"
		for name in first second third; do grep -Eq "0x[0-9A-Fa-f]+ _${name}$" "$dir/$mode.info"; done
		grep -Eq 'lazy-load +@loader_path/liblazy.dylib$' "$dir/$mode.info"
		grep -Eq 'lazy-load +@loader_path/Later.framework/Later$' "$dir/$mode.info"
		if "$runtime"; then arch "-$cpu" "$dir/$mode"; fi
	done
	if "$linker" -arch "$cpu" -platform_version macos 27.0 "$sdk_version" -syslibroot "$sdk" \
		"$dir/address.o" -lSystem -lazy_library "$dir/liblazy.dylib" -o "$dir/address" > "$dir/address.log" 2>&1; then
		echo 'Unexpectedly linked an address reference into a lazy dylib' >&2
		exit 1
	fi
	grep -q 'cannot be lazy loaded' "$dir/address.log"
	printf 'PASS %s lazy dylib and framework metadata (runtime %s)\n' "$cpu" "$runtime"
done
