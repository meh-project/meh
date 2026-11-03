#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$root/mehc/mehc
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-linux-arm64-poll.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "linux_arm64_poll_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "self-hosted compiler not found"
MEH_CACHE_DIR="$tmp/cache" "$compiler" emit-ir \
	"$root/tests/toolchain/event_poll.meh" -T linux/arm64 --profile-symbols -o "$tmp/event.ll" --force >/dev/null

grep -q '@const.SyscallPoll = private constant i64 0' "$tmp/event.ll" || fail "arm64 poll syscall was not disabled"
grep -q '@const.SyscallPpoll = private constant i64 73' "$tmp/event.ll" || fail "arm64 ppoll syscall number is wrong"

echo "linux arm64 poll syscall: ok"
