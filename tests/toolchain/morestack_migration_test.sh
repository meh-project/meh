#!/bin/sh
set -eu

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) targets=arm64 ;;
	Darwin:x86_64) targets=x86_64 ;;
	*) echo 'morestack migration: omitted (requires Darwin)'; exit 0 ;;
esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] || { echo 'morestack migration: timeout is required' >&2; exit 1; }
if [ "$targets" = arm64 ] && "$timeout" -k 2 10 arch -x86_64 /usr/bin/true 2>/dev/null; then
	targets="$targets x86_64"
fi
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
stdlib=${1:-$root/stdlib}
fixture="$root/tests/toolchain/fixtures/morestack_migration"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-morestack-migration.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "morestack migration: artifacts preserved in $tmp" >&2; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

for target in $targets; do
	# Extract the production trampoline so the test cannot silently test a copy.
	awk '
		$0 == "_meh_morestack:" { found = 1; print ".text\n.globl _meh_morestack" }
		found && /^\.globl / { exit }
		found { print }
		END { if (!found) exit 1 }
	' "$stdlib/runtime/asm/context_darwin_$target.s" > "$tmp/morestack_$target.s"
	"$timeout" -k 5 60 clang -arch "$target" -O2 -std=c11 -Wall -Wextra -Werror \
		"$fixture/policy.c" "$fixture/probe_$target.s" "$tmp/morestack_$target.s" \
		-o "$tmp/probe_$target"
	"$timeout" -k 2 10 arch -"$target" "$tmp/probe_$target"
done
