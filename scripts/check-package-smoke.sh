#!/bin/sh
# Fast host-only staged-package smoke test.
# Stages a host release archive into a temporary directory outside the checkout,
# verifies its contents against tools/release_manifest.json and mehkfile, and
# compiles + runs both dynamic and static hello-world programs with the
# relocated mehc (no runtime/ source tree present).
set -eu
export COPYFILE_DISABLE=1

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
export TMPDIR=${TMPDIR:-/tmp/meh-build}
mkdir -p "$TMPDIR"

builder=
while [ "$#" -gt 0 ]; do
	case $1 in
	-h|--help)
		echo 'usage: check-package-smoke.sh [builder]'
		exit 0
		;;
	*)
		[ -z "$builder" ] || { echo 'usage: check-package-smoke.sh [builder]' >&2; exit 2; }
		builder=$1
		;;
	esac
	shift
done

if [ -z "$builder" ]; then
	if [ -n "${MEHC:-}" ]; then
		builder=$MEHC
	elif [ -x "$root/mehc/mehc" ]; then
		builder=$root/mehc/mehc
	else
		builder=$(command -v mehc 2>/dev/null) || {
			echo 'error: no mehc compiler found; pass builder, set MEHC, or build ./mehc/mehc' >&2
			exit 1
		}
	fi
fi
case $builder in
/*) ;;
*) builder=$(CDPATH= cd -- "$(dirname -- "$builder")" && pwd -P)/$(basename -- "$builder") ;;
esac
[ -x "$builder" ] || { echo "error: compiler is not executable: $builder" >&2; exit 1; }

case $(uname -s) in
Darwin) host_os=darwin; target_flags="--macos-version 15.0" ;;
Linux) host_os=linux; target_flags="" ;;
FreeBSD) host_os=freebsd; target_flags="" ;;
*) echo "error: unsupported host OS: $(uname -s)" >&2; exit 1 ;;
esac
case $(uname -m) in
arm64|aarch64) host_arch=arm64 ;;
x86_64|amd64) host_arch=x86_64 ;;
*) echo "error: unsupported host arch: $(uname -m)" >&2; exit 1 ;;
esac

work=$(mktemp -d "$TMPDIR/meh-pkg-smoke.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

version=$("$root/scripts/source-version.sh" "$root")
archive=$work/meh-host.tgz

echo "package-smoke: packaging host archive ($host_os/$host_arch, $version)" >&2
# shellcheck disable=SC2086
"$builder" package "$root" --stdlib "$root/stdlib" --format tgz $target_flags -o "$archive"

echo "package-smoke: verifying archive against tools/release_manifest.json and mehkfile" >&2
MEHC=$builder "$root/scripts/release-tool" compiler "$root" "$version" "$host_os" "$host_arch" "$archive" "$work/staged"

staged_mehc=$work/staged/meh/bin/mehc
[ -x "$staged_mehc" ] || { echo "error: missing staged compiler: $staged_mehc" >&2; exit 1; }
if [ ! -f "$work/staged/meh/runtime/runtime.meh" ]; then
	echo "error: staged archive is missing runtime/runtime.meh" >&2
	exit 1
fi
if [ -d "$work/staged/meh/stdlib/runtime" ]; then
	echo "error: staged archive must keep runtime separate from stdlib/" >&2
	exit 1
fi

echo "package-smoke: verifying relocated shared-provider tools (ms, mehdoc)" >&2
(
	cd "$work"
	ms_out=$("$work/staged/meh/bin/ms" -e 'println("ms-ok")')
	if [ "$ms_out" != "ms-ok" ]; then
		echo "error: unexpected relocated ms output: $ms_out" >&2
		exit 1
	fi
	printf '@mod main\nfn fib(n:int64) int64 { if n < 2 { ret n } ret fib(n - 1) + fib(n - 2) }\nfn main() { println(fib(10)) }\n' > "$work/ms-jit.meh"
	ms_jit_out=$("$work/staged/meh/bin/ms" "$work/ms-jit.meh")
	if [ "$ms_jit_out" != "55" ]; then
		echo "error: unexpected relocated ms JIT output: $ms_jit_out" >&2
		exit 1
	fi
	"$work/staged/meh/bin/mehdoc" --help >/dev/null
)

printf '@mod main\n@inc os\nfn main() { println("staged-ok:" + os.Pid().str()) }\n' > "$work/hello.meh"

echo "package-smoke: compiling and running dynamic hello-world from relocated install" >&2
(
	cd "$work"
	"$staged_mehc" build "$work/hello.meh" -o "$work/hello-dyn"
	out=$("$work/hello-dyn")
	case $out in
	staged-ok:*) ;;
	*) echo "error: unexpected dynamic output: $out" >&2; exit 1 ;;
	esac
)

linked_deps()
{
	case $host_os in
	darwin) otool -L "$1" ;;
	*) readelf -d "$1" | grep NEEDED || true ;;
	esac
}

assert_links()
{
	bin=$1
	lib=$2
	deps=$(linked_deps "$bin")
	case $deps in
	*"$lib"*) ;;
	*) echo "error: expected $bin to link $lib; got: $deps" >&2; exit 1 ;;
	esac
}

assert_not_links()
{
	bin=$1
	lib=$2
	deps=$(linked_deps "$bin")
	case $deps in
	*"$lib"*) echo "error: unexpected link to $lib in $bin" >&2; exit 1 ;;
	esac
}

echo "package-smoke: auditing linked shared-provider graphs" >&2
assert_links "$work/hello-dyn" "libmeh_runtime"
assert_links "$work/hello-dyn" "libmeh_std"
for forbidden in libmeh_compress libmeh_image libmeh_net libmeh_toolchain libmeh_check libmeh_script
do
	assert_not_links "$work/hello-dyn" "$forbidden"
done
assert_links "$work/staged/meh/bin/mld" "libmeh_toolchain"
assert_not_links "$work/staged/meh/bin/mld" "libmeh_check"
assert_not_links "$work/staged/meh/bin/mld" "libmeh_script"
for required in libmeh_runtime libmeh_std libmeh_compress libmeh_net libmeh_toolchain libmeh_check libmeh_script
do
	assert_links "$work/staged/meh/bin/ms" "$required"
done

echo "package-smoke: compiling and running static hello-world from relocated install" >&2
(
	cd "$work"
	"$staged_mehc" build "$work/hello.meh" --static -o "$work/hello-static"
	out=$("$work/hello-static")
	case $out in
	staged-ok:*) ;;
	*) echo "error: unexpected static output: $out" >&2; exit 1 ;;
	esac
)

echo "package-smoke: cross-compiling static hello-world from relocated install" >&2
(
	cd "$work"
	for cross_target in darwin/x86_64 linux/arm64 linux/x86_64 freebsd/arm64 freebsd/x86_64 windows/x86_64
	do
		slug=$(printf '%s' "$cross_target" | tr '/' '-')
		extra=
		case $cross_target in
		darwin/*) extra="--macos-version 15.0" ;;
		esac
		# shellcheck disable=SC2086
		"$staged_mehc" build "$work/hello.meh" -T "$cross_target" --static-runtime --static-stdlib $extra -o "$work/hello-$slug"
		[ -s "$work/hello-$slug" ] || { echo "error: missing cross-compiled binary for $cross_target" >&2; exit 1; }
	done
)

echo "package-smoke: all host and cross staged-package checks passed" >&2
