#!/bin/sh
set -eu
compiler=${1:?usage: source_directory_output_test.sh COMPILER STDLIB}
stdlib=${2:?usage: source_directory_output_test.sh COMPILER STDLIB}
case "$compiler" in
	/*) ;;
	*) compiler="$(pwd)/$compiler" ;;
esac
case "$stdlib" in
	/*) ;;
	*) stdlib="$(pwd)/$stdlib" ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-dir-output.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Preserve any installed plugin directory before isolating the build cache.
orig_plugin_dir=${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}
if [ -d "$orig_plugin_dir" ]; then
	export MEH_PLUGIN_DIR="$orig_plugin_dir"
fi
export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

mkdir -p "$tmp/work/cmd/trowel/sub"

cat >"$tmp/work/cmd/trowel/a_helper.meh" <<'EOF'
@mod main

fn greeting() string
{
	ret "trowel:OK"
}
EOF

cat >"$tmp/work/cmd/trowel/z_main.meh" <<'EOF'
@mod main

fn main()
{
	println(greeting())
}
EOF

# 1. Plain directory build names output after directory, not alphabetically first .meh file
(
	cd "$tmp/work"
	"$compiler" build cmd/trowel --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ -e "$tmp/work/a_helper" ]; then
		echo "FAIL: created a_helper instead of trowel" >&2
		exit 1
	fi
	if [ ! -x "$tmp/work/trowel" ]; then
		echo "FAIL: missing expected binary ./trowel" >&2
		exit 1
	fi
	out=$("$tmp/work/trowel")
	if [ "$out" != "trowel:OK" ]; then
		echo "FAIL: unexpected output from ./trowel: $out" >&2
		exit 1
	fi

	# Warm cache replay preserves directory output name
	rm -f "$tmp/work/trowel"
	"$compiler" build cmd/trowel --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ ! -x "$tmp/work/trowel" ]; then
		echo "FAIL: warm build did not recreate ./trowel" >&2
		exit 1
	fi

	# mehc clean cmd/trowel removes ./trowel
	"$compiler" clean cmd/trowel
	if [ -e "$tmp/work/trowel" ]; then
		echo "FAIL: mehc clean cmd/trowel did not remove ./trowel" >&2
		exit 1
	fi

	# mehc run cmd/trowel builds and runs ./trowel
	out=$("$compiler" run cmd/trowel --static-runtime --static-stdlib --stdlib "$stdlib")
	if [ "$out" != "trowel:OK" ]; then
		echo "FAIL: mehc run cmd/trowel output: $out" >&2
		exit 1
	fi
	"$compiler" clean cmd/trowel

	# Trailing slash produces ./trowel
	"$compiler" build cmd/trowel/ --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ ! -x "$tmp/work/trowel" ] || [ -e "$tmp/work/a_helper" ]; then
		echo "FAIL: trailing slash build did not produce ./trowel" >&2
		exit 1
	fi
	rm -f "$tmp/work/trowel"

	# Explicit -o overrides directory name
	"$compiler" build cmd/trowel -o "$tmp/work/custom_bin" --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ ! -x "$tmp/work/custom_bin" ] || [ -e "$tmp/work/trowel" ]; then
		echo "FAIL: -o override did not work as expected" >&2
		exit 1
	fi
	rm -f "$tmp/work/custom_bin"
)

# 2. Building "." inside cmd/trowel produces ./trowel
(
	cd "$tmp/work/cmd/trowel"
	"$compiler" build . --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ -e "$tmp/work/cmd/trowel/a_helper" ]; then
		echo "FAIL: build . created a_helper" >&2
		exit 1
	fi
	if [ ! -x "$tmp/work/cmd/trowel/trowel" ]; then
		echo "FAIL: build . did not create ./trowel" >&2
		exit 1
	fi
	out=$("$tmp/work/cmd/trowel/trowel")
	if [ "$out" != "trowel:OK" ]; then
		echo "FAIL: build . output: $out" >&2
		exit 1
	fi
	"$compiler" clean .
	if [ -e "$tmp/work/cmd/trowel/trowel" ]; then
		echo "FAIL: mehc clean . did not remove ./trowel" >&2
		exit 1
	fi
)

# 3. Building ".." from a subdirectory produces ./trowel
(
	cd "$tmp/work/cmd/trowel/sub"
	"$compiler" build .. --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ ! -x "$tmp/work/cmd/trowel/sub/trowel" ] || [ -e "$tmp/work/cmd/trowel/sub/a_helper" ]; then
		echo "FAIL: build .. did not create ./trowel" >&2
		exit 1
	fi
	rm -f "$tmp/work/cmd/trowel/sub/trowel"
)

# 4. Windows target appends .exe to directory output name
(
	cd "$tmp/work"
	"$compiler" build cmd/trowel -T windows/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib"
	if [ ! -f "$tmp/work/trowel.exe" ] || [ -e "$tmp/work/a_helper.exe" ] || [ -e "$tmp/work/a_helper" ]; then
		echo "FAIL: windows/x86_64 build did not produce ./trowel.exe" >&2
		exit 1
	fi
	rm -f "$tmp/work/trowel.exe"
)

echo "PASS: source_directory_output_test.sh"
