#!/bin/sh
# Fast cross-target smoke check for runtime, stdlib, platform-specific syntax,
# and AMD64/Windows mehc contracts. Run before tagging or after touching
# stdlib/runtime/, mehc/amd64/, or platform-specific files.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"

builder=
epoch=
check_docs=no
while [ "$#" -gt 0 ]; do
	case $1 in
	--epoch)
		[ "$#" -ge 2 ] || { echo 'usage: check-cross-targets.sh [--epoch TAG] [--check-docs] [builder]' >&2; exit 2; }
		shift
		epoch=$1
		;;
	--check-docs)
		check_docs=yes
		;;
	-h|--help)
		echo 'usage: check-cross-targets.sh [--epoch TAG] [--check-docs] [builder]'
		exit 0
		;;
	*)
		[ -z "$builder" ] || { echo 'usage: check-cross-targets.sh [--epoch TAG] [--check-docs] [builder]' >&2; exit 2; }
		builder=$1
		;;
	esac
	shift
done

if [ -z "$builder" ]; then
	builder=${MEHC:-$(command -v mehc)}
fi
[ -x "$builder" ] || { echo "error: compiler is not executable: $builder" >&2; exit 1; }

work=$(mktemp -d "$TMPDIR/meh-cross-smoke.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

epoch_args()
{
	if [ -n "$epoch" ]; then
		printf '%s\n' --cache-compiler-epoch "$epoch"
	fi
}

echo 'cross-smoke: parsing and shaping all repository .meh files' >&2
(cd "$root" && "$builder" test "$root/tests/syntax/parse_all_sources.meh" --stdlib "$root/stdlib" --static)

smoke=$work/smoke.meh
printf '@mod main\nfn main() { println("ok") }\n' > "$smoke"

build_smoke()
{
	label=$1
	target=$2
	out=$3
	shift 3
	echo "cross-smoke: runtime+stdlib $label" >&2
	if [ -n "$epoch" ]; then
		"$builder" build "$smoke" -T "$target" --stdlib "$root/stdlib" --cache-compiler-epoch "$epoch" --force "$@" -o "$out"
	else
		"$builder" build "$smoke" -T "$target" --stdlib "$root/stdlib" --force "$@" -o "$out"
	fi
}

build_smoke darwin/x86_64 darwin/x86_64 "$work/smoke-darwin-x86_64" --macos-version 15.0
build_smoke windows/x86_64 windows/x86_64 "$work/smoke-windows-x86_64.exe" --shared-runtime external
build_smoke linux/arm64 aarch64-unknown-linux-musl "$work/smoke-linux-arm64"
build_smoke linux/x86_64 x86_64-unknown-linux-musl "$work/smoke-linux-x86_64"
build_smoke freebsd/arm64 freebsd/arm64 "$work/smoke-freebsd-arm64"
build_smoke freebsd/x86_64 freebsd/x86_64 "$work/smoke-freebsd-x86_64"

build_mehc()
{
	label=$1
	target=$2
	out=$3
	shift 3
	echo "cross-smoke: mehc $label" >&2
	# Run from $work so per-target provider directories do not dirty $root/mehc.
	if [ -n "$epoch" ]; then
		"$builder" build "$root/mehc" -T "$target" --stdlib "$root/stdlib" --cache-compiler-epoch "$epoch" --force "$@" -o "$out"
	else
		"$builder" build "$root/mehc" -T "$target" --stdlib "$root/stdlib" --force "$@" -o "$out"
	fi
}

build_mehc darwin/x86_64 darwin/x86_64 "$work/mehc-darwin-x86_64" --macos-version 15.0
build_mehc windows/x86_64 windows/x86_64 "$work/mehc-windows-x86_64.exe" --shared-runtime external

echo 'cross-smoke: ms windows/x86_64' >&2
if [ -n "$epoch" ]; then
	"$builder" build "$root/tools/ms" -T windows/x86_64 --stdlib "$root/stdlib" --cache-compiler-epoch "$epoch" --force --shared-runtime external -o "$work/ms-windows-x86_64.exe"
	"$builder" build "$root/tools/mehlange" -T windows/x86_64 --stdlib "$root/stdlib" --cache-compiler-epoch "$epoch" --force --static-runtime --static-stdlib -o "$work/mehlange-windows-x86_64.exe"
else
	"$builder" build "$root/tools/ms" -T windows/x86_64 --stdlib "$root/stdlib" --force --shared-runtime external -o "$work/ms-windows-x86_64.exe"
	"$builder" build "$root/tools/mehlange" -T windows/x86_64 --stdlib "$root/stdlib" --force --static-runtime --static-stdlib -o "$work/mehlange-windows-x86_64.exe"
fi

# Remove any per-target provider directories that mehc build may create under $root/mehc or $root/tools/ms.
rm -rf "$root/mehc/darwin-x86_64"* "$root/mehc/windows-x86_64"* "$root/tools/ms/windows-x86_64"* "$root/tools/mehlange/windows-x86_64"*

if [ "$check_docs" = yes ] && [ -d "$root/../meh-docs" ]; then
	docs=$root/../meh-docs
	echo 'cross-smoke: checking meh-docs reference freshness and links' >&2
	"$builder" build "$docs/scripts/generate-reference.meh" --static-runtime --static-stdlib --stdlib "$root/stdlib" -o "$work/generate-reference" >/dev/null
	"$work/generate-reference" "$root/stdlib" "$work/reference"
	diff -qr "$work/reference" "$docs/reference" || { echo 'error: meh-docs/reference is out of date' >&2; exit 1; }
	(cd "$docs" && "$builder" script --stdlib "$root/stdlib" "$docs/scripts/check-links.meh" >/dev/null)
fi

echo 'cross-smoke: all checks passed' >&2
