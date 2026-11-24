#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in
	Linux:x86_64) arch=x86_64 ;;
	Linux:aarch64) arch=arm64 ;;
	*) exit 0 ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
work=$(mktemp -d /tmp/meh-profile-linux.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Linux profiler artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
"${CC:-cc}" -O2 -Wall -Wextra -Werror "$root/tests/toolchain/fixtures/profile_linux_amd64/driver.c" \
	"$root/stdlib/runtime/asm/profile_linux_$arch.s" -o "$work/check"
timeout -k 2 15 "$work/check"
