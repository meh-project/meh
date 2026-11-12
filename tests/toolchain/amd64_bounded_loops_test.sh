#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_bounded_loops_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-bounded.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Bounded loop artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_bounded_loops"
cp "$fixture/main.meh" "$work/main.meh"
cp "$fixture/driver.c" "$work/driver.c"
cat >> "$work/main.meh" <<'MEH'
fn Budget(n:int64,seed:int64) int64
{
	for i=0;i<4;i+=1
	{
MEH
index=0
while [ "$index" -lt 120 ]; do printf '\t\tseed += i\n' >> "$work/main.meh"; index=$((index+1)); done
printf '\t}\n\tret seed+n\n}\n' >> "$work/main.meh"
printf 'fn DataBudget(n:uint64,seed:uint64) uint64\n{\n' >> "$work/main.meh"
index=0
while [ "$index" -lt 5 ]; do
	printf '\tfor i%s:uint64=0;i%s<n;i%s+=1 { if i%s == 16 { break }; value%s:uint64 = 18446744073709551615 - i%s; seed += value%s * i%s }\n' "$index" "$index" "$index" "$index" "$index" "$index" "$index" "$index" >> "$work/main.meh"
	index=$((index+1))
done
printf '\tret seed\n}\n' >> "$work/main.meh"
timeout=$(command -v gtimeout || command -v timeout)
case "$(uname -s):$(uname -m)" in Darwin:*) target=darwin/amd64;; Linux:x86_64) target=linux/amd64;; *) exit 1;; esac
for pipeline in legacy registers; do
	run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/bounded.o"
	case "$target" in darwin/*) run /usr/bin/clang -arch x86_64 -O2 -Wall -Wextra -Werror "$work/driver.c" "$work/bounded.o" -o "$work/check";; *) run "${CC:-cc}" -O2 -Wall -Wextra -Werror "$work/driver.c" "$work/bounded.o" -o "$work/check";; esac
	run "$timeout" -k 2 30 "$work/check"; cat "$work/command.log"
done
for target in linux/amd64 freebsd/amd64 netbsd/amd64 openbsd/amd64; do
	run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE=registers MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target "$target" --force -o "$work/bounded.o"
done
