#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_command_arguments_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-command-arguments.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Command argument artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_command_arguments=$(object_test_source "$root/tests/object/macho_command_arguments.meh" "$tmp/source-macho_command_arguments")
MEH_COMMAND_ARGUMENT_DIR="$tmp" MEH_CACHE_DIR="$tmp/cache" "$compiler" test \
	"$source_macho_command_arguments" --stdlib "$root/stdlib" \
	--static-runtime --static-stdlib --workers 1 --timeout 30
policy="$tmp/search-policy"
for kind in library framework; do
	set -- -arch arm64 -dylib -platform_version macos 15 15 -syslibroot "$policy/sdk" -o "$policy/apple-output" "$policy/input.o"
	if [ "$kind" = library ]; then
		set -- "$@" -lmehpolicy
		flag=-L; search="$policy/sdk/usr/lib"
	else
		set -- "$@" -framework MehPolicy
		flag=-F; search="$policy/sdk/System/Library/Frameworks"
	fi
	/usr/bin/ld "$@"
	if /usr/bin/ld "$@" -Z > "$policy/apple-$kind-rejected.log" 2>&1; then
		echo "Apple ld searched implicit $kind paths with -Z" >&2; exit 1
	fi
	/usr/bin/ld "$@" -Z "$flag" "$search"
	set -- -arch arm64 -dylib -platform_version macos 15 15 -syslibroot "$policy/sdk" -o "$policy/apple-output" "$policy/input.o"
	if [ "$kind" = library ]; then
		set -- "$@" -lazy_library "$policy/sdk/usr/lib/libmehpolicy.tbd"
	else
		set -- "$@" -lazy_framework MehPolicy
	fi
	/usr/bin/ld "$@" > "$policy/apple-$kind-lazy.log" 2>&1
	grep -q 'deployment target version is too low' "$policy/apple-$kind-lazy.log"
	/usr/bin/otool -L "$policy/apple-output" | grep -qi mehpolicy
done
