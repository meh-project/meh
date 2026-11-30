#!/bin/bash
# Focused regressions for compiler findings from security acceptance.
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: compiler_regressions.sh COMPILER [selfhost]}
selfhost=${2:-}
case $selfhost in
	''|selfhost) ;;
	*) echo "usage: compiler_regressions.sh COMPILER [selfhost]" >&2; exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export  MEH_CACHE_DIR="$tmp/cache"
bound=$(command -v gtimeout || command -v timeout)
for fixture in byte_literals unsigned_arithmetic qualified_runtime error_zero member_owned_field; do
	for level in 0 1 2 3 s; do
		label="$fixture-O$level"
		opt="-O$level"
		case "$selfhost:$level" in
			selfhost:0) opt="--opt none" ;;
			selfhost:1) opt="--opt debug" ;;
			selfhost:2) opt="--opt balanced" ;;
			selfhost:3) opt="--opt speed" ;;
			selfhost:s) opt="--opt size" ;;
		esac
		if ! "$bound" -k 2 600 "$compiler" build --stdlib "$root/stdlib" "$root/tests/security/$fixture/main.meh" \
			$opt ${MEH_TEST_RUNTIME_ARGS:-} -o "$tmp/test" --force > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2
			echo "$label build failed" >&2
			exit 1
		fi
		if ! "$bound" -k 2 10 "$tmp/test" > "$tmp/run.log" 2>&1; then
			cat "$tmp/run.log" >&2
			echo "$label failed" >&2
			exit 1
		fi
		echo "$label passed"
	done
done
if "$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/invalid_byte_list_element.meh" > "$tmp/reject.log" 2>&1; then
	echo 'accepted an out-of-range byte literal' >&2
	exit 1
fi
rg -q "(cannot initialise|out of range|cannot assign|overflows|does not fit)" "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; exit 1; }
# Keep a structural check too: LLVM poison need not manifest in every run.
raw_opt="-O0"
raw_source="$root/tests/security/unsigned_arithmetic/main.meh"
if [ "$selfhost" = selfhost ]; then
	# The current IR backend targets WASI. Inspect the same arithmetic bodies
	# independently of the host-only environment reader used by main.
	sed -e '/^@inc os$/d' -e '/^fn main()/,$d' "$raw_source" > "$tmp/arithmetic.meh"
	raw_source="$tmp/arithmetic.meh"
	raw_opt="--opt none --profile-symbols --freestanding -T wasm32-unknown-wasi"
fi
"$compiler" emit-ir --stdlib "$root/stdlib" "$raw_source" $raw_opt \
	${MEH_TEST_RUNTIME_ARGS:-} -o "$tmp/raw.ll" --force
awk '/^define .*unsigned(Add|Subtract|Multiply)\(/ { active=1; found++ }
	active && / (add|sub|mul) (nsw|nuw)/ { bad=1 }
	active && /^}/ { active=0 }
	END { exit bad || found != 3 }' "$tmp/raw.ll" || { echo 'unsigned arithmetic carries overflow promises' >&2; exit 1; }
echo 'compiler security regressions passed'
