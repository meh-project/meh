#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-freebsd-context.XXXXXX")
trap 'rm -rf "$work"' EXIT

# These ELF SysV routines can also be exercised on an amd64 Linux host.
# The control does not invoke FreeBSD syscalls or OS signal handling.
"${CC:-cc}" -O2 -Wall -Wextra -Werror -pthread -Wl,-z,noexecstack \
	"$root/tests/toolchain/fixtures/amd64_runtime_tls/freebsd_context.c" \
	"$root/stdlib/runtime/asm/context_freebsd_x86_64.s" -o "$work/context"
"$work/context"
