#!/bin/sh
set -eu

compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-arm64-interface-cancellation.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"
	else printf 'ARM64 interface cancellation artefacts: %s\n' "$tmp" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
export MEH_CACHE_DIR="$tmp/cache" MEH_TRACE_PHASES=1
fixtures="$root/tests/toolchain/fixtures"
for source in "$fixtures/amd64_hosted/interface_call_arguments/main.meh" "$fixtures/arm64_interface_argument_cancellation.meh"; do
	if ! "$timeout_bin" -k 5 180 "$compiler" build "$source" --target darwin/arm64 --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		exit 1
	fi
	grep -Eq '^MEH_METRIC 1 modules .* arm64-object-native$' "$tmp/build.log"
	if ! MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2
		exit 1
	fi
	if ! cmp -s "$tmp/expected.stderr" "$tmp/stderr"; then
		diff -u "$tmp/expected.stderr" "$tmp/stderr" >&2 || true
		exit 1
	fi
done
grep -Fx 'ARM64 interface argument cancellation ok' "$tmp/stdout"
