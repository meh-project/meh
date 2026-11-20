#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: http_request_format_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-http-request-format.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'HTTP request format artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/stdlib"
cp -R "$stdlib/." "$tmp/stdlib/"
cp "$root/stdlib/http/"*.meh "$tmp/stdlib/http/"
cp "$root/tests/toolchain/fixtures/http_request_format_probe.meh" "$tmp/stdlib/http/"
# Substitute only the network dependency. Exercise the actual URL caller and
# HTTP/2 protocol implementation against an in-memory settings/response stream.
call='holder, ce = connectWithStore(scheme, host, port, store)'
if [ "$(grep -Fc "$call" "$tmp/stdlib/http/client.meh")" -ne 1 ]; then echo 'HTTP request connection seam changed' >&2; exit 1; fi
sed 's/holder, ce = connectWithStore(scheme, host, port, store)/holder, ce = RequestFormatHTTP2Connect(scheme, host, port, store)/' "$tmp/stdlib/http/client.meh" > "$tmp/client.meh"
mv "$tmp/client.meh" "$tmp/stdlib/http/client.meh"
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$root/tests/toolchain/fixtures/http_request_format/main.meh" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok HTTP request authority formatting (169 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
	printf 'HTTP request format: %s passed (169 checks, zero leaks)\n' "$backend"
done
