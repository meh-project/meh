#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: linker_boundaries_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?provide a full physically frozen stdlib containing the linker repairs}
cache=${3:-}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-linker-boundaries.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Linker boundary artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/files"
cp "$root/tests/object/fixtures/linker_boundaries/main.meh" "$tmp/unit/main.meh"
[ -n "$cache" ] || cache="$tmp/cache"
export MEH_CACHE_DIR="$cache"
unset MEH_LEAK
# Apple's linker is an independent policy reference; no object compiler or C helper is needed.
if [ "$(uname -s)" = Darwin ]; then
	cat > "$tmp/files/previous.tbd" <<'TBD'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /current.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ '$ld$previous$/previous.dylib$1.0$1$12.0$14.0$_moved$' ]
    weak-symbols: [ _moved ]
...
TBD
	cat > "$tmp/files/strong.tbd" <<'TBD'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /strong.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ _moved ]
...
TBD
	for order in weak-first strong-first weak-only; do
		set -- "$tmp/files/previous.tbd" "$tmp/files/strong.tbd"
		[ "$order" != strong-first ] || set -- "$tmp/files/strong.tbd" "$tmp/files/previous.tbd"
		[ "$order" != weak-only ] || set -- "$tmp/files/previous.tbd"
		/usr/bin/ld -arch arm64 -platform_version macos 13.0 15.0 -dylib -u _moved "$@" -o "$tmp/reference.dylib" > "$tmp/$order.reference.log" 2>&1
		/usr/bin/nm -m "$tmp/reference.dylib" > "$tmp/$order.symbols.log"
		expected=strong; [ "$order" != weak-only ] || expected=previous
		grep -q "(from $expected)" "$tmp/$order.symbols.log"
	done
	rm "$tmp/reference.dylib"
fi
limit=$(command -v gtimeout || command -v timeout || true)
[ -n "$limit" ] || { echo 'timeout command required' >&2; exit 1; }
for backend in ${MEH_LINKER_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$limit" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	MEH_LEAK=1 "$limit" -k 2 20 "$tmp/check" "$tmp/files" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
	cat "$tmp/$backend.run.log"
	grep -q '^ok linker boundaries (110 checks)$' "$tmp/$backend.run.log"
	grep -q '^meh leak report: 0 object(s) never freed (0 bytes total)$' "$tmp/$backend.run.log"
	rm "$tmp/check"
done
