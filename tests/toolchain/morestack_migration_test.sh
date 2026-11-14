#!/bin/sh
set -eu

case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) targets=arm64 ;;
	Darwin:x86_64) targets=x86_64 ;;
	Linux:x86_64) targets=linux-x86_64 ;;
	*) echo 'morestack migration: omitted (requires Darwin or Linux amd64)'; exit 0 ;;
esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] || { echo 'morestack migration: timeout is required' >&2; exit 1; }
if [ "$targets" = arm64 ] && "$timeout" -k 2 10 arch -x86_64 /usr/bin/true 2>/dev/null; then
	targets="$targets x86_64"
fi
if [ -n "${MEH_MORESTACK_LINUX_RUNNER:-}" ] && [ "$targets" != linux-x86_64 ]; then
	targets="$targets linux-x86_64"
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
	symbol=_meh_morestack
	assembly="$stdlib/runtime/asm/context_darwin_$target.s"
	if [ "$target" = linux-x86_64 ]; then
		symbol=meh_morestack
		assembly="$stdlib/runtime/asm/context_linux_x86_64.s"
	fi
	# Extract the production trampoline so the test cannot silently test a copy.
	awk -v symbol="$symbol" '
		$0 == symbol ":" { found = 1; print ".text\n.globl " symbol }
		found && /^\.globl / { exit }
		found { print }
		END { if (!found) exit 1 }
	' "$assembly" > "$tmp/morestack_$target.s"
	if [ "$target" = linux-x86_64 ]; then
		sed -e 's/_probe/probe/g' -e 's/_original_sp/original_sp/g' \
			-e 's/_expected_sp/expected_sp/g' -e 's/_expected_fp/expected_fp/g' \
			-e 's/_meh_morestack/meh_morestack/g' "$fixture/probe_x86_64.s" > "$tmp/probe_linux.s"
		printf '.set MEH_LINUX_TLS,1\n' > "$tmp/linux.s"
		cat "$tmp/probe_linux.s" "$tmp/morestack_$target.s" >> "$tmp/linux.s"
		printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$tmp/linux.s"
		if [ -n "${MEH_MORESTACK_LINUX_RUNNER:-}" ]; then
			"$MEH_MORESTACK_LINUX_RUNNER" "$tmp/linux.s" "$fixture/policy.c"
		else
			"$timeout" -k 5 60 "${CC:-cc}" -O2 -std=c11 -Wall -Wextra -Werror \
				"$fixture/policy.c" "$tmp/linux.s" -o "$tmp/probe_linux"
			"$timeout" -k 2 10 "$tmp/probe_linux"
		fi
		continue
	fi
	"$timeout" -k 5 60 clang -arch "$target" -O2 -std=c11 -Wall -Wextra -Werror \
		"$fixture/policy.c" "$fixture/probe_$target.s" "$tmp/morestack_$target.s" \
		-o "$tmp/probe_$target"
	"$timeout" -k 2 10 arch -"$target" "$tmp/probe_$target"
done
