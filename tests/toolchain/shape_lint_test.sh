#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/shape-lint.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fixtures=$root/tests/toolchain/fixtures/shape-lint
cp -R "$fixtures/." "$tmp/"
lint() { "$compiler" shape --lint --stdlib "$stdlib" "$@"; }

lint "$tmp/warnings" 2>"$tmp/findings"
for rule in redundant-copy redundant-has unused-import unused-declaration; do
	grep -Fq "warning: [$rule]" "$tmp/findings"
done
test "$(grep -cF 'warning: [redundant-copy]' "$tmp/findings")" = 2
grep -Fq "No references to imported module 'strings'" "$tmp/findings"
grep -Fq "unused variable 'unusedLocal'" "$tmp/findings"
if lint --check "$tmp/warnings/main.meh" 2>/dev/null; then exit 1; fi
lint --check "$tmp/advisory" 2>"$tmp/findings"
for rule in generic-duplicate match-chain narrow-import; do
	grep -Fq "advisory: [$rule]" "$tmp/findings"
done
lint --check "$tmp/clean" 2>"$tmp/findings"
test ! -s "$tmp/findings"
(cd "$tmp/advisory" && lint --check) 2>"$tmp/findings"
grep -Fq '[generic-duplicate]' "$tmp/findings"
for flag in -p -F -P -d -l -c -r; do
	if lint "$flag" "$tmp/clean" 2>/dev/null; then exit 1; fi
done
mkdir "$tmp/target"
printf 'fn Platform() int64 { ret 1 }\n' >"$tmp/target/platform_darwin_arm64.meh"
printf 'fn Platform() int64 { ret false }\n' >"$tmp/target/platform_windows_x86_64.meh"
lint --check --target darwin/arm64 "$tmp/target"
if lint --target windows/x86_64 "$tmp/target" 2>/dev/null; then exit 1; fi
if lint --target invalid "$tmp/clean" 2>/dev/null; then exit 1; fi
if lint "$tmp/missing.meh" 2>/dev/null; then exit 1; fi
printf 'fn Broken() int64 { ret false }\n' >"$tmp/broken.meh"
if lint "$tmp/broken.meh" 2>/dev/null; then exit 1; fi
for group in clean warnings advisory; do diff -r "$fixtures/$group" "$tmp/$group"; done
echo "shape lint: ok"
