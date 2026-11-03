#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$root/mehc/mehc" build "$root/tests/toolchain/terminal_state.meh" -o "$tmp/terminal-state" --force >/dev/null
"$root/mehc/mehc" build "$root/tests/toolchain/terminal_raw_input.meh" -o "$tmp/terminal-raw-input" --force >/dev/null

case "$(uname -s)" in
Darwin)
	output=$(script -q /dev/null sh -c 'stty rows 24 cols 80 istrip inlcr igncr ixon ixoff ixany iexten echonl; exec "$1"' sh "$tmp/terminal-state")
	raw_output=$( (sleep 1; printf '\003'; sleep 1; printf '\032\303\251\015\012\021\023\026x'; sleep 1) | script -q /dev/null sh -c 'stty rows 24 cols 80 istrip inlcr igncr ixon ixoff ixany iexten echonl; exec "$1"' sh "$tmp/terminal-raw-input")
	;;
Linux)
	output=$(script -q -c "stty rows 24 cols 80 istrip inlcr igncr ixon ixoff ixany iexten echonl; exec '$tmp/terminal-state'" /dev/null)
	raw_output=$( (sleep 1; printf '\003'; sleep 1; printf '\032\303\251\015\012\021\023\026x'; sleep 1) | script -q -c "stty rows 24 cols 80 istrip inlcr igncr ixon ixoff ixany iexten echonl; exec '$tmp/terminal-raw-input'" /dev/null)
	;;
*)
	exit 0
	;;
esac
case "$output" in
*"terminal state ok"*) ;;
*) printf '%s\n' "$output" >&2; exit 1 ;;
esac
case "$raw_output" in
*"raw bytes 3 26 195 169 13 10 17 19 22 120"*) ;;
*) printf '%s\n' "$raw_output" >&2; exit 1 ;;
esac

# Raw input must produce no echo, including ECHONL and high-bit bytes.
clean_raw=$(printf '%s' "$raw_output" | tr -d '\r\n')
if [ "$clean_raw" != 'raw bytes 3 26 195 169 13 10 17 19 22 120' ]; then
	printf '%s\n' "$raw_output" >&2
	exit 1
fi
