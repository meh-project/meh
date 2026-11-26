#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_shared_tuples_test.sh COMPILER TARGET [RUNNER]}
target=${2:?target required}
runner=${3:-}
case "$target" in
	darwin/amd64) suffix=dylib; rpath=@loader_path ;;
	linux/amd64|x86_64-linux-*) suffix=so; rpath='$ORIGIN' ;;
	*) printf 'Expected a macOS or Linux AMD64 target\n' >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-shared-tuples.XXXXXX")
trap 'status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf "AMD64 tuple test artefacts: %s\n" "$work" >&2; fi' EXIT
cp -R "$root/tests/toolchain/fixtures/amd64_shared_tuples/." "$work/"
if [ "$suffix" = dylib ]; then
	sed 's/libresults\.so/libresults.dylib/' "$work/app/main.meh" > "$work/app/darwin.meh"
	mv "$work/app/darwin.meh" "$work/app/main.meh"
fi

unset MEH_BACKEND MEH_AMD64_CALLABLE_ABI
export MEH_CACHE_DIR="$work/cache"
build() (
	source=$1; output=$2
	set -- build "$source" --stdlib "$root/stdlib" --target "$target" \
		--runtime full --shared-runtime external --static-stdlib --strip never -o "$output" --force
	if [ -n "${AMD64_HOSTED_CC:-}" ]; then set -- "$@" --cc "$AMD64_HOSTED_CC"; fi
	if [ -n "${AMD64_HOSTED_LD:-}" ]; then set -- "$@" --linker "$AMD64_HOSTED_LD"; fi
	"$compiler" "$@"
)
library="$work/libresults.$suffix"
build "$work/provider" "$library"
"$compiler" lib abi "$library" | ruby -rjson -e '
	abi = JSON.parse(STDIN.read)
	tuples = abi.fetch("functions").select { |entry| entry.fetch("results").size > 1 }
	abort "missing checked tuple entries" unless tuples.size == 4 &&
		tuples.all? { |entry| entry.fetch("nativeSymbol") == entry.fetch("abiSymbol") + ".amd64" }
'
build "$work/app/main.meh" "$work/consumer"
test -f "$work/libmeh_runtime_full.$suffix"
set --
if [ "$suffix" = dylib ]; then set -- -arch x86_64; fi
"${AMD64_HOSTED_CC:-cc}" "$@" -std=c11 -O2 -Wall -Wextra -Werror -fno-omit-frame-pointer \
	"$work/caller.c" "$library" -Wl,-rpath,"$rpath" -o "$work/caller"

run() {
	if [ -n "$runner" ]; then
		"$runner" "$1" "$work/libmeh_runtime_full.$suffix" "$library"
	elif [ "$suffix" = dylib ]; then
		/usr/bin/arch -x86_64 "$1"
	else
		"$1"
	fi
}
run "$work/caller"
MEH_LEAK=1 run "$work/consumer" > "$work/stdout" 2> "$work/stderr"
grep -Fx 'Direct and coroutine tuple calls passed' "$work/stdout"
grep -Fx 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/stderr"
