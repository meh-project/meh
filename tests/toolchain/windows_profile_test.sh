#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
stdlib=$2
work=$3
minimum_samples=0
if [ "${4:-}" = --require-thread-cpu ]; then
	: "${WINDOWS_AMD64_RUNNER:?--require-thread-cpu requires WINDOWS_AMD64_RUNNER}"
	minimum_samples=1
fi
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
mkdir -p "$work"
cd "$work"
cat > main.meh <<'MEH'
@inc os

fn busyWork(value:uint64) uint64
{
	for i = 0; i < 25000000; i += 1 { value = (value ^ uint64(i)) * 1664525 + 1013904223 }
	ret value
}

fn main() int64
{
	end = clock() + 1300
	value:uint64 = 1
	for clock() < end { value = busyWork(value) }
	os.ProfileStop()
	os.ProfileStop()
	if value == uint64(0) { ret 1 }
	ret 73
}
MEH
build() {
	"$compiler" build "$1" --stdlib "$stdlib" --target windows/amd64 \
		--runtime "$2" --static-runtime --static-stdlib --profile-symbols -o "$3"
}
build main.meh auto auto.exe
"$readobj" --coff-imports auto.exe > auto.imports
if grep -Eq 'Symbol: (GetThreadContext|GetThreadTimes|Thread32First)' auto.imports; then exit 1; fi
if strings auto.exe | grep -Fq 'MEH_PROFILE_OUTPUT'; then exit 1; fi
build main.meh full native.exe
"$readobj" --coff-imports native.exe > native.imports
for name in GetThreadContext GetThreadTimes GetProcessIdOfThread Thread32First; do
	grep -Fq "Symbol: $name" native.imports
done
[ -n "${WINDOWS_AMD64_RUNNER:-}" ] || exit 0

# Some compatibility runners report zero thread CPU time even in a busy loop.
# Supply a controlled clock for the context-capture and report regression.
mkdir controlled
{ printf '@asm windows/amd64 "clock.s"\n'; cat main.meh; } > controlled/main.meh
cat > controlled/clock.s <<'ASM'
.data
.p2align 3
sample_clock:
	.quad 0
.text
.globl GetThreadTimes
GetThreadTimes:
	movq $0, (%rdx)
	movq $0, (%r8)
	movq $0, (%r9)
	movq 40(%rsp), %r10
	addq $1, sample_clock(%rip)
	movq sample_clock(%rip), %rax
	movq %rax, (%r10)
	movl $1, %eax
	retq
ASM
build controlled/main.meh full controlled.exe
run_profile() {
	result=0
	MEH_PROFILE_OUTPUT="$2" MEH_PROFILE_INTERVAL_US=100000 MEH_PROFILE_MAX_SAMPLES=2 \
		"$WINDOWS_AMD64_RUNNER" "$work/$1" || result=$?
	test "$result" -eq 73
	grep -Fxq 'MEHPROFILE 3' "$2"
}
run_profile native.exe native.profile
if ! awk -v minimum="$minimum_samples" '$1 == "samples" { ok = ($2 >= minimum && $2 <= 2) } END { exit !ok }' native.profile; then
	printf 'Expected %s to 2 samples from GetThreadTimes\n' "$minimum_samples" >&2
	exit 1
fi
if [ "$minimum_samples" = 1 ]; then
	bash "$root/scripts/profile-report.sh" native.profile "$work/native.exe" > native-report.txt
	grep -Fq 'busyWork' native-report.txt
fi
run_profile controlled.exe controlled.profile
grep -Fxq 'samples 2' controlled.profile
awk '$1 == "dropped" { ok = ($2 >= 1) } END { exit !ok }' controlled.profile
bash "$root/scripts/profile-report.sh" controlled.profile "$work/controlled.exe" > report.txt
grep -Fq 'busyWork' report.txt
printf '%s\n' 'ok Windows AMD64 sampler, bounded buffer and PE profile report'
