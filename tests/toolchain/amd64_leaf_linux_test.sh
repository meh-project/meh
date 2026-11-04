#!/bin/sh
set -eu
object=${1:?usage: amd64_leaf_linux_test.sh OBJECT [FIXTURES]}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures=${2:-$root/tests/toolchain/fixtures/amd64_leaf}
case "$(uname -s):$(uname -m)" in Linux:x86_64) ;; *) printf 'An amd64 Linux execution host is required\n' >&2; exit 1 ;; esac
case "$object" in /*) ;; *) object="$PWD/$object" ;; esac
tmp=$(mktemp -d /tmp/meh-amd64-leaf-linux.XXXXXX)
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'AMD64 leaf Linux artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$tmp/command.log" 2>&1; then cat "$tmp/command.log" >&2; exit 1; fi; }
leaf_timeout=$(command -v timeout || true)
[ -n "$leaf_timeout" ] || { printf 'A timeout utility is required for loop execution controls\n' >&2; exit 1; }
export LC_ALL=C
run "${READELF:-readelf}" -h -S -s -r -W "$object"
cp "$tmp/command.log" "$tmp/inspection.log"
grep -Fq 'Advanced Micro Devices X86-64' "$tmp/inspection.log"
grep -Eq '[1-9][0-9]* FUNC +GLOBAL +DEFAULT +[0-9]+ leaf.Six$' "$tmp/inspection.log"
grep -Fq 'There are no relocations in this file.' "$tmp/inspection.log"
printf 'amd64 leaf scalar execution passed\n' > "$tmp/expected"
for mode in pie non-pie archive shared; do
	case "$mode" in
		pie) run "${CC:-cc}" -fPIE -pie "$fixtures/driver.c" "$fixtures/registers.S" "$object" -o "$tmp/probe" ;;
		non-pie) run "${CC:-cc}" -no-pie "$fixtures/driver.c" "$fixtures/registers.S" "$object" -o "$tmp/probe" ;;
		archive)
			run "${AR:-ar}" rcs "$tmp/libleaf.a" "$object"
			run "${CC:-cc}" "$fixtures/driver.c" "$fixtures/registers.S" "$tmp/libleaf.a" -o "$tmp/probe" ;;
		shared)
			run "${CC:-cc}" -shared "$object" -o "$tmp/libleaf.so"
			run "${CC:-cc}" "$fixtures/driver.c" "$fixtures/registers.S" -L "$tmp" -lleaf "-Wl,-rpath,$tmp" -o "$tmp/probe" ;;
	esac
	"$leaf_timeout" -k 2 30 "$tmp/probe" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
	cmp "$tmp/expected" "$tmp/stdout"
	[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; exit 1; }
done
printf 'AMD64 leaf Linux records, PIE, non-PIE, archive and shared execution passed\n'
