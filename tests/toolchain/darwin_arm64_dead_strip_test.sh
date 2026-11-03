#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
case $compiler in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case $stdlib in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-dead-strip.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'dead-strip test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
cc=$(sh "$root/scripts/llvm-tool.sh" clang)
ar=$(sh "$root/scripts/llvm-tool.sh" llvm-ar)
readobj=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
mkdir "$tmp/library"
cat > "$tmp/library/exports.meh" <<'MEH'
@mod probe
struct Pair { left:int64; right:int64 }
fn Record(value:int64) int64
{
	original = new Pair{left:value, right:1}
	copied = original
	if copied != original { ret -1 }
	ret copied.left + copied.right
}
fn Kept(value:int64) int64
{
	result = int64(0)
	for i = int64(0); i < value; i += 1
	{
		if (i & 1) == 0 { result += i }
		else { result -= i }
	}
	ret result
}
fn Unused() int64 { ret 99 }
MEH
cat > "$tmp/consumer.c" <<'C'
#include "probe.h"
int main(void)
{
	return probe_record(41) != 42 ||
		probe_kept(-1) != 0 || probe_kept(0) != 0 ||
		probe_kept(1) != 0 || probe_kept(2) != -1 || probe_kept(5) != 2;
}
C
for backend in darwin-arm64 llvm; do
	mkdir "$tmp/$backend"
	selector=
	if [[ $backend == llvm ]]; then selector=llvm; fi
	if ! MEH_BACKEND=$selector MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build \
		"$tmp/library/exports.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		-Obalanced --force -o "$tmp/$backend/libprobe.a" > "$tmp/$backend/build.log" 2>&1; then
		cat "$tmp/$backend/build.log" >&2
		exit 1
	fi
	nm -gU "$tmp/$backend/libprobe.a" > "$tmp/$backend/archive-symbols"
	rg -q ' T _probe.Unused$' "$tmp/$backend/archive-symbols"
	"$cc" "$tmp/consumer.c" -I "$tmp/$backend" "$tmp/$backend/libprobe.a" \
		-Wl,-dead_strip -Wl,-map,"$tmp/$backend/link.map" -o "$tmp/$backend/consumer"
	"$timeout_bin" -k 5 10 "$tmp/$backend/consumer"
	nm -gU "$tmp/$backend/consumer" > "$tmp/$backend/consumer-symbols"
	if rg -q ' T _probe.Unused$' "$tmp/$backend/consumer-symbols"; then
		printf '%s retained the uncalled library export\n' "$backend" >&2
		exit 1
	fi
	if [[ $backend == darwin-arm64 ]]; then
		"$ar" t "$tmp/$backend/libprobe.a" > "$tmp/$backend/members"
		IFS= read -r member < "$tmp/$backend/members"
		"$ar" p "$tmp/$backend/libprobe.a" "$member" > "$tmp/$backend/main.o"
		"$readobj" --file-headers "$tmp/$backend/main.o" > "$tmp/$backend/header"
		rg -q 'SubsectionsViaSymbols|MH_SUBSECTIONS_VIA_SYMBOLS' "$tmp/$backend/header"
		nm -an "$tmp/$backend/main.o" > "$tmp/$backend/local-symbols"
		if rg -q ' [tT] \.Lmeh[0-9]+' "$tmp/$backend/local-symbols"; then
			printf 'internal branch labels escaped into the object symbol table\n' >&2
			exit 1
		fi
	fi
done
printf 'dead stripping: uncalled export removed, conditional branches preserved, function atoms retained\n'
