#!/usr/bin/env bash
set -euo pipefail
export MEH_BACKEND=llvm

root="$(cd "$(dirname "$0")/../.." && pwd)"
. "$root/scripts/bench-lib.sh"
seed="${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}"
mode=${2:-all}
case "$mode" in
	all|report) ;;
	*) echo 'usage: profile_test.sh [SEED] [all|report]' >&2; exit 2 ;;
esac
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-profile.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "profile_test: $*" >&2
	exit 1
}

# Exercise report policy without rebuilding a compiler. The deterministic
# symboliser covers both raw-address forms returned by atos and failures.
mkdir "$tmp/report-tools" "$tmp/report-temporary"
cat > "$tmp/report-tools/uname" <<'SH'
#!/bin/sh
if [ "$1" = -s ]; then echo Darwin; else exec /usr/bin/uname "$@"; fi
SH
cat > "$tmp/report-tools/atos" <<'SH'
#!/bin/sh
[ "$#" = 5 ] && [ "$1" = -o ] && [ "$2" = '/probe with spaces' ] && [ "$3" = -l ] && [ "$4" = 0x1000 ] || exit 2
for address do :; done
case "$address" in
	0x1010) echo 'knownFunction (in probe) + 0' ;;
	0x1020) echo '0x1020' ;;
	0x1030) echo '0x1030 (in probe)' ;;
	0x1040) echo '??' ;;
	0x1050) exit 0 ;;
	*) exit 1 ;;
esac
SH
chmod +x "$tmp/report-tools/uname" "$tmp/report-tools/atos"
while read -r label token unresolved expected; do
	printf 'MEHPROFILE 3\nsamples 1\ndropped 0\nimage 0 0x1000 /probe with spaces\nsample %s\n' "$token" > "$tmp/report.profile"
	TMPDIR="$tmp/report-temporary" PATH="$tmp/report-tools:$PATH" bash "$root/scripts/profile-report.sh" "$tmp/report.profile" > "$tmp/report.out"
	grep -Fq "$expected" "$tmp/report.out" || fail "wrong symbol result: $label"
	grep -Fxq "unresolved addresses: $unresolved" "$tmp/report.out" || fail "wrong unresolved count: $label"
	for leftover in "$tmp/report-temporary/"*; do
		[ ! -e "$leftover" ] || fail "report temporary file leaked: $label"
	done
done <<'CASES'
known 0:10 0 knownFunction
raw-address 0:20 1 <unresolved:0:20>
address-with-image 0:30 1 <unresolved:0:30>
unknown-symbol 0:40 1 <unresolved:0:40>
empty-symbol 0:50 1 <unresolved:0:50>
failed-symboliser 0:60 1 <unresolved:0:60>
unknown-image 9:10 1 <unresolved:9:10>
CASES
mkdir -p "$tmp/report-llvm/bin"
cat > "$tmp/report-tools/uname" <<'SH'
#!/bin/sh
if [ "$1" = -s ]; then echo Linux; else exec /usr/bin/uname "$@"; fi
SH
cat > "$tmp/report-llvm/bin/llvm-symbolizer-23" <<'SH'
#!/bin/sh
if [ "$1" = --version ]; then echo 'LLVM version 23.1.0'; exit 0; fi
[ "$#" = 4 ] && [ "$1" = --demangle ] && [ "$2" = --inlining ] &&
	[ "$3" = "--obj=$REPORT_IMAGE" ] && [ "$4" = 0x10 ] || exit 2
echo elfFunction
SH
chmod +x "$tmp/report-llvm/bin/llvm-symbolizer-23"
printf '\177ELF' > "$tmp/probe with spaces"
printf 'MEHPROFILE 3\nsamples 1\ndropped 0\nimage 0 0x1000 %s\nsample 0:10\n' "$tmp/probe with spaces" > "$tmp/report.profile"
REPORT_IMAGE="$tmp/probe with spaces" MEH_LLVM_PREFIX="$tmp/report-llvm" PATH="$tmp/report-tools:$PATH" \
	TMPDIR="$tmp/report-temporary" bash "$root/scripts/profile-report.sh" "$tmp/report.profile" > "$tmp/report.out"
grep -Fq elfFunction "$tmp/report.out" || fail 'ELF report did not use the resolved LLVM symboliser'
grep -Fxq 'unresolved addresses: 0' "$tmp/report.out" || fail 'wrong ELF unresolved count'
echo 'profile report controls: ok'
[ "$mode" != report ] || exit 0

bench_require_root "$root"
[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/stage2.log" 2>&1 || {
	cat "$tmp/stage2.log" >&2
	fail "could not build stage2"
}

mkdir -p "$tmp/workspaces"
env -u MEH_RUNTIME -u MEH_RUNTIME_LIB TMPDIR="$tmp/workspaces"  \
	MEH_CACHE_DIR="$tmp/trace-cache" MEH_TRACE_PHASES=1 MEH_LLVM_SHARDS=2 "$tmp/stage2" \
	build "$MEH_BENCH_ROOT/compiler/workload.meh" -o "$tmp/workload" --force \
	>"$tmp/trace.stdout" 2>"$tmp/trace.stderr" || {
	cat "$tmp/trace.stderr" >&2
	fail "profiled build failed"
}
[ -z "$(find "$tmp/workspaces" -name 'mehc-build-*' -print -quit)" ] || \
	fail "successful build left a temporary workspace"

for phase in source-load build-blocks module-load resolve analyse ir ir-register ir-declarations ir-globals ir-top-level ir-functions ir-finalise opt partition llc runtime native-sources link finalise
do
	grep -q "^MEH_PHASE BEGIN .* $phase$" "$tmp/trace.stderr" || fail "missing begin record for $phase"
	done

for metric in ir-bytes ir-lines ir-functions generic-instances llvm-shards optimised-ir-bytes object-bytes binary-bytes
do
	grep -Eq "^MEH_METRIC [0-9]+ [^ ]+ .* $metric$" "$tmp/trace.stderr" || fail "missing metric record for $metric"
done
grep -Eq '^MEH_METRIC 2 shards .* llvm-shards$' "$tmp/trace.stderr" || fail "explicit LLVM sharding was not exercised"

awk '
$1 == "MEH_PHASE" && $2 == "BEGIN" {
	key = $4 SUBSEP $5
	starts[key]++
	next
}
$1 == "MEH_PHASE" && $2 == "END" {
	key = $6 SUBSEP $7
	if (starts[key] == 0) errors++
	if ($3 !~ /^[0-9]+ms$/ || $4 !~ /^[0-9]+ms$/ || ($5 != "ok" && $5 != "error")) errors++
	ends[key]++
}
END {
	for (key in starts) if (starts[key] != ends[key]) errors++
	if (errors != 0) exit 1
}' "$tmp/trace.stderr" || fail "phase records were not paired"

awk '
$1 == "MEH_PHASE" && $2 == "BEGIN" {
	stack[++depth] = $5
	next
}
$1 == "MEH_PHASE" && $2 == "END" {
	if (depth == 0 || stack[depth] != $7) errors++
	else depth--
}
END {
	if (depth != 0 || errors != 0) exit 1
}' "$tmp/trace.stderr" || fail "phase records were not properly nested"

analysis_begin=$(grep -n '^MEH_PHASE BEGIN .* analyse$' "$tmp/trace.stderr" | cut -d: -f1)
module_begin=$(grep -n '^MEH_PHASE BEGIN .* module-load$' "$tmp/trace.stderr" | cut -d: -f1)
module_end=$(grep -n '^MEH_PHASE END .* module-load$' "$tmp/trace.stderr" | cut -d: -f1)
analysis_end=$(grep -n '^MEH_PHASE END .* analyse$' "$tmp/trace.stderr" | cut -d: -f1)
[ "$analysis_begin" -lt "$module_begin" ] || fail "module loading was not nested in analysis"
[ "$module_end" -lt "$analysis_end" ] || fail "analysis ended before module loading"

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
	MEH_CACHE_DIR="$tmp/no-trace-cache" "$tmp/stage2" \
	build "$MEH_BENCH_ROOT/compiler/workload.meh" -o "$tmp/no-trace" --force \
	>"$tmp/no-trace.stdout" 2>"$tmp/no-trace.stderr" || fail "unprofiled build failed"
if grep -Eq '^MEH_(PHASE|METRIC) ' "$tmp/no-trace.stderr"; then
	fail "trace records emitted when profiling was disabled"
fi

printf 'fn main(\n' >"$tmp/invalid.meh"
if env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
	MEH_CACHE_DIR="$tmp/failure-cache" MEH_TRACE_PHASES=1 "$tmp/stage2" \
	build "$tmp/invalid.meh" -o "$tmp/invalid" --force \
	>"$tmp/failure.stdout" 2>"$tmp/failure.stderr"
then
	fail "invalid source unexpectedly built"
fi
grep -q '^MEH_PHASE END .* error .* source-load$' "$tmp/failure.stderr" || \
	fail "failed source load did not close its phase"

cat >"$tmp/missing.meh" <<'MEH'
extern fn profileMissingSymbol()
fn main() { profileMissingSymbol() }
MEH
if env -u MEH_RUNTIME -u MEH_RUNTIME_LIB TMPDIR="$tmp/workspaces"  \
	MEH_CACHE_DIR="$tmp/link-failure-cache" "$tmp/stage2" \
	build "$tmp/missing.meh" -o "$tmp/missing" --force \
	>"$tmp/link-failure.stdout" 2>"$tmp/link-failure.stderr"
then
	fail "missing native symbol unexpectedly linked"
fi
[ -z "$(find "$tmp/workspaces" -name 'mehc-build-*' -print -quit)" ] || \
	fail "failed build left a temporary workspace"

echo "profile reporting: ok"
