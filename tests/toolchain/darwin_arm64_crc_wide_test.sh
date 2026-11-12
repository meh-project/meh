#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) printf 'Native CRC regression requires Darwin ARM64\n' >&2; exit 1;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-crc-wide.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Wide CRC artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp "$root/tests/toolchain/fixtures/crc_wide/main.meh" "$tmp/"
# Reuse the independent C oracle exercised by the amd64/LLVM controls.
ruby - "$root/tests/toolchain/fixtures/amd64_bits/crc.c" "$tmp/reference.c" <<'RUBY'
source=File.read(ARGV[0])
helper=source[/static uint64_t crc_reference\(.*?\n\}/m] or raise 'missing CRC C oracle'
File.write(ARGV[1],"#include <stdint.h>\n"+helper+"\nuint64_t CRCReference(uint64_t crc,uint64_t value,uint64_t polynomial,int64_t count) { return crc_reference(crc,value,polynomial,(unsigned)count); }\n")
RUBY
if ! MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/main.meh" --stdlib "$root/stdlib" --target darwin/arm64 --static-runtime --static-stdlib --force -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
if ! "$tmp/check" > "$tmp/output.log" 2>&1; then cat "$tmp/output.log" >&2; exit 1; fi
grep -qx 'wide CRC C oracle: ok' "$tmp/output.log"
printf 'Wide CRC native execution: independent C oracle passes\n'
