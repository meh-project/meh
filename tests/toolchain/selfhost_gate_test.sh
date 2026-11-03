#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir "$tmp/bin"
cat >"$tmp/compiler" <<'STUB'
#!/bin/sh
set -eu
if [ "$1" = version ]; then echo 'mehc (test)'; exit; fi
if [ -n "${TEST_ARG_LOG:-}" ]; then printf '%s\n' "$@" >>"$TEST_ARG_LOG"; fi
printf '%s|%s|%s\n' "$0" "$MEH_CACHE_DIR" "$*" >>"$TEST_LOG"
[ "${TEST_FAIL:-}" != "$(basename "$0")" ] || { echo 'build diagnostic' >&2; exit 7; }
output=
while [ "$#" -gt 0 ]; do
	if [ "$1" = -o ]; then output=$2; shift; fi
	shift
done
[ "${TEST_MISSING:-}" != "$(basename "$output")" ] || exit 0
cp "$TEST_COMPILER" "$output"
chmod +x "$output"
if [ "${TEST_MISMATCH:-0}" = 1 ] && [ "$(basename "$output")" = third ]; then echo '# changed content' >>"$output"; fi
STUB
chmod +x "$tmp/compiler"
cat >"$tmp/gate" <<'RUN'
#!/bin/sh
set -eu
SELFHOST_SCRIPTS_DIR=$TEST_ROOT/scripts
. "$SELFHOST_SCRIPTS_DIR/selfhost-lib.sh"
selfhost_verify "$TEST_ROOT" "$TEST_COMPILER" "$1"
RUN
chmod +x "$tmp/gate"
export TEST_ROOT=$root TEST_COMPILER=$tmp/compiler TEST_LOG=$tmp/builds
"$tmp/gate" "$tmp/success" >"$tmp/success.log" 2>&1
[ "$(wc -l <"$TEST_LOG" | tr -d ' ')" = 3 ]
[ "$(cut -d'|' -f2 "$TEST_LOG" | sort -u | wc -l | tr -d ' ')" = 3 ]
[ "$(grep -c -- '--opt=balanced .*--force' "$TEST_LOG")" = 3 ]
for stage in first second third; do [ -f "$tmp/success/$stage.log" ]; done
: >"$TEST_LOG"
MEH_SELFHOST_STATIC=1 MEH_SELFHOST_CPU=cortex-a76 "$tmp/gate" "$tmp/cpu" >"$tmp/cpu.log" 2>&1
[ "$(grep -c -- '--static-runtime --static-stdlib --cpu=cortex-a76' "$TEST_LOG")" = 3 ]
[ "$(cut -d'|' -f2 "$TEST_LOG" | sort -u | wc -l | tr -d ' ')" = 1 ]
for stage in first second third; do [ -d "$tmp/cpu/$stage-cache" ]; done
linker_case=0
for linker in mld "$tmp/tool path/odd-linker"; do
	linker_case=$((linker_case + 1))
	: >"$TEST_LOG"
	: >"$tmp/arguments"
	MEH_SELFHOST_LINKER="$linker" TEST_ARG_LOG="$tmp/arguments" "$tmp/gate" "$tmp/linker-$linker_case" >"$tmp/linker.log" 2>&1
	[ "$(grep -Fxc -- "--linker=$linker" "$tmp/arguments")" = 3 ]
done
for builder in compiler first second; do
	: >"$TEST_LOG"
	if TEST_FAIL=$builder "$tmp/gate" "$tmp/fail-$builder" >"$tmp/failure" 2>&1; then exit 1; fi
	grep -q 'build diagnostic' "$tmp/failure"
	case $builder in compiler) count=1 ;; first) count=2 ;; second) count=3 ;; esac
	[ "$(wc -l <"$TEST_LOG" | tr -d ' ')" = "$count" ]
done
if TEST_MISSING=third "$tmp/gate" "$tmp/missing" >"$tmp/missing.log" 2>&1; then exit 1; fi
grep -q 'produced no executable' "$tmp/missing.log"
if TEST_MISMATCH=1 "$tmp/gate" "$tmp/mismatch" >"$tmp/mismatch.log" 2>&1; then exit 1; fi
grep -q 'compiler content mismatch' "$tmp/mismatch.log"
cat >"$tmp/bin/shasum" <<'STUB'
#!/bin/sh
echo 'hash diagnostic' >&2
exit 9
STUB
chmod +x "$tmp/bin/shasum"
if PATH="$tmp/bin:$PATH" "$tmp/gate" "$tmp/hash-fail" >"$tmp/hash.log" 2>&1; then exit 1; fi
grep -q 'hash diagnostic' "$tmp/hash.log"
grep -q 'cannot hash' "$tmp/hash.log"
# A recognised, malformed Mach-O must fail instead of falling back to raw bytes.
SELFHOST_SCRIPTS_DIR=$root/scripts
. "$SELFHOST_SCRIPTS_DIR/selfhost-lib.sh"
printf '\317\372\355\376broken' >"$tmp/broken"
if selfhost_hash "$tmp/broken" "$tmp" >"$tmp/broken.log" 2>&1; then exit 1; fi
grep -q 'unsupported Mach-O header' "$tmp/broken.log"
echo 'self-host gate: ok'
# UUID variation is accepted, but a change to ordinary content is rejected.
perl -e 'print pack("V8", 0xfeedfacf, 0x100000c, 0, 2, 1, 24, 0, 0), pack("V2", 0x1b, 24), "a" x 16, "code"' >"$tmp/macho-a"
perl -e 'print pack("V8", 0xfeedfacf, 0x100000c, 0, 2, 1, 24, 0, 0), pack("V2", 0x1b, 24), "b" x 16, "code"' >"$tmp/macho-b"
selfhost_compare "$tmp/macho-a" "$tmp/macho-b" "$tmp"
printf 'changed' >>"$tmp/macho-b"
if selfhost_compare "$tmp/macho-a" "$tmp/macho-b" "$tmp" >"$tmp/content.log" 2>&1; then exit 1; fi
cat >"$tmp/bin/perl" <<'STUB'
#!/bin/sh
echo 'normalisation diagnostic' >&2
exit 11
STUB
chmod +x "$tmp/bin/perl"
if (PATH="$tmp/bin:$PATH"; export PATH; selfhost_hash "$tmp/macho-a" "$tmp") >"$tmp/normalise.log" 2>&1; then exit 1; fi
grep -q 'normalisation diagnostic' "$tmp/normalise.log"
echo 'Mach-O comparison: ok'
if [ "$(uname -s)" = Darwin ]; then
	printf 'int main(void) { return 0; }\n' >"$tmp/main.c"
	cc "$tmp/main.c" -o "$tmp/signed-a"
	cp "$tmp/signed-a" "$tmp/signed-b"
	codesign --force --sign - --identifier meh.test.a "$tmp/signed-a"
	codesign --force --sign - --identifier meh.test.longer.identifier.b "$tmp/signed-b"
	selfhost_compare "$tmp/signed-a" "$tmp/signed-b" "$tmp"
	codesign --verify --strict "$tmp/signed-a"
	codesign --verify --strict "$tmp/signed-b"
	echo 'Mach-O signing metadata: ok'
fi
