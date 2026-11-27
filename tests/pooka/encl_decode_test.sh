#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: encl_decode_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-encl-decode.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'ENCL decoder artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ruby "$root/tests/pooka/encl_decode_fixtures.rb" "$tmp"
export MEH_CACHE_DIR="$tmp/cache"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$root/tests/pooka/encl_decode.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
	set --; while IFS= read -r name; do set -- "$@" "$tmp/$name.encl"; done < "$tmp/valid.list"
	MEH_LEAK=1 "$tmp/check" "$@" > "$tmp/actual" 2> "$tmp/leaks"
	cmp "$tmp/expected" "$tmp/actual"
	cmp "$tmp/expected-leaks" "$tmp/leaks"
	MEH_LEAK=1 "$tmp/check" "$tmp"/bad-*.encl 2> "$tmp/leaks"
	cmp "$tmp/expected-leaks" "$tmp/leaks"
	MEH_BACKEND="$backend" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mob"
	for image in "$@"; do "$tmp/mob" "$image" > "$tmp/inspection"; grep -q '^ENCL version ' "$tmp/inspection"; done
	"$tmp/mob" "$tmp/v3.encl" > "$tmp/inspection"
	grep -q 'build-identity: 2 bytes hex=00ff' "$tmp/inspection"
	"$tmp/mob" "$tmp/v3-bss.encl" > "$tmp/inspection"
	grep -q 'fixup: data+0 target-segment=1 target-offset=15' "$tmp/inspection"
	for image in "$tmp"/bad-*.encl; do
		if "$tmp/mob" "$image" > "$tmp/rejection" 2>&1; then echo "mob accepted $image" >&2; exit 1; fi
		grep -q 'encl:' "$tmp/rejection"
	done
done
if [ -n "${ENNUI_ROOT:-}" ]; then
	mkdir -p "$tmp/loader/userspace" "$tmp/loader/abi"
	cp "$ENNUI_ROOT/src/userspace/encl.meh" "$tmp/loader/userspace/encl.meh"
	cp "$ENNUI_ROOT/abi/contract.meh" "$tmp/loader/abi/contract.meh"
	cp "$root/tests/pooka/loader.meh" "$tmp/loader/main.meh"
	printf '@inc mehk\nfn targets() {}\n' > "$tmp/loader/mehkfile"
	MEH_BACKEND= "$compiler" build "$tmp/loader/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/loader-check"
	"$tmp/loader-check" "$@"
	for image in "$tmp"/bad-*.encl; do
		if "$tmp/loader-check" "$image" > "$tmp/loader-rejection" 2>&1; then echo "Ennui accepted negative fixture $image" >&2; exit 1; fi
	done
fi
printf 'ENCL decoder and mob: legacy/chunked images, metadata, fixups and malformed boundaries pass\n'
