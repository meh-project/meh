#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-runtime.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "${MEH:-$root/mehc/mehc}"

command -v clang >/dev/null 2>&1 || {
	echo "darwin runtime assembly: clang not found" >&2
	exit 1
}

for target in x86_64 arm64
do
	triple="$target-apple-darwin"
	for source in "$root"/stdlib/runtime/asm/*darwin_"$target".s
	do
		object="$tmp/$(basename "$source" .s).o"
		clang --target="$triple" -c "$source" -o "$object"
	done

	objects="$tmp"/*darwin_"$target".o
	for symbol in meh_ctx_switch meh_ctx_restore meh_morestack meh_native_page_size meh_native_processor_count meh_crc32_ieee_native meh_crc32_ieee_update_native meh_alloc meh_alloc_bytes meh_retain meh_release meh_chan_new meh_str_new meh_str_from_cstring meh_list_new meh_map_new meh_map_set meh_map_get meh_map_delete meh_map_len meh_map_iter meh_map_retain meh_map_release
	do
		object_symbols=$("$object_inspector" -g $objects) || exit 1
		if ! printf '%s\n' "$object_symbols" | grep -Eq "[[:space:]]_?$symbol([[:space:]]|$)"
		then
			echo "darwin runtime assembly ($target): missing $symbol" >&2
			exit 1
		fi
	done
	object_symbols=$("$object_inspector" -u $objects) || exit 1
	if printf '%s\n' "$object_symbols" | grep -Eq '[[:space:]]_getpagesize([[:space:]]|$)'
	then
		echo "darwin runtime assembly ($target): still depends on getpagesize" >&2
		exit 1
	fi
	object_symbols=$("$object_inspector" -u $objects) || exit 1
	if printf '%s\n' "$object_symbols" | grep -Eq '[[:space:]]_localtime_r([[:space:]]|$)'
	then
		echo "darwin runtime assembly ($target): still depends on localtime_r" >&2
		exit 1
	fi
	profile_objects="$tmp/profile_darwin_${target}.o"
	object_symbols=$("$object_inspector" -u "$profile_objects") || exit 1
	if ! printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_(sigaction|setitimer)([[:space:]]|$)'
	then
		echo "darwin profiler assembly ($target): must use libc signal/timer wrappers" >&2
		exit 1
	fi
done

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64)
		clang -O2 -std=c11 -Wall -Wextra -Werror \
			"$root/tests/toolchain/fixtures/darwin_arm64_crc32/main.c" \
			"$tmp/crc32_native_darwin_arm64.o" "$tmp/crc32_update_darwin_arm64.o" \
			-o "$tmp/crc32-test"
		"$tmp/crc32-test"
		;;
esac

case "$(uname -s):$(uname -m)" in
	Darwin:*)
		clang -arch x86_64 -O2 -std=c11 -Wall -Wextra -Werror \
			"$root/tests/toolchain/fixtures/darwin_arm64_crc32/main.c" \
			"$tmp/crc32_native_darwin_x86_64.o" "$tmp/crc32_update_darwin_x86_64.o" \
			-o "$tmp/crc32-amd64-test"
		if arch -x86_64 /usr/bin/true 2>/dev/null; then
			arch -x86_64 "$tmp/crc32-amd64-test"
			awk '
				/^\.globl / {
					emit = ($2 ~ /^_meh_stage2_(mutex|cond)_/)
				}
				emit { print }
			' "$root/stdlib/runtime/asm/context_darwin_x86_64.s" > "$tmp/scheduler-lock.s"
			clang -arch x86_64 -O2 -std=c11 -Wall -Wextra -Werror -pthread \
				"$root/tests/toolchain/fixtures/darwin_amd64_scheduler/lock.c" \
				"$tmp/scheduler-lock.s" "$root/stdlib/runtime/asm/syscall_darwin_x86_64.s" \
				-o "$tmp/scheduler-lock-test"
			arch -x86_64 "$tmp/scheduler-lock-test"
			printf 'Darwin amd64 scheduler mutex and condition wait pass\n'
			clang -arch x86_64 -O2 -std=c11 -Wall -Wextra -Werror -Wl,-dead_strip \
				"$root/tests/toolchain/fixtures/darwin_amd64_scheduler/host_call.c" \
				"$tmp/host_call_darwin_x86_64.o" -o "$tmp/host-call-test"
			arch -x86_64 "$tmp/host-call-test"
			printf 'Darwin amd64 host-stack bridge preserves C results\n'
		else
			printf 'SKIP Darwin amd64 CRC execution: Intel host or Rosetta required\n'
			printf 'SKIP Darwin amd64 scheduler mutex execution: Intel host or Rosetta required\n'
			printf 'SKIP Darwin amd64 host-stack execution: Intel host or Rosetta required\n'
		fi
		;;
esac

echo "darwin runtime assembly: x86_64 and arm64 sources compile and export required symbols"
