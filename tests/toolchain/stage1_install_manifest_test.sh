#!/bin/sh
set -eu

cmake=$1
build_dir=$2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stage1-manifest.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "stage1_install_manifest_test: $*" >&2
	exit 1
}

"$cmake" --install "$build_dir" --prefix "$tmp/prefix" >/dev/null
compiler="$tmp/prefix/bin/mehc"
manifest="$tmp/prefix/stdlib/json/manifest.json"
[ -x "$compiler" ] || fail "installed compiler is missing"
[ -f "$manifest" ] || fail "installed stdlib manifest is missing"
[ ! -e "$tmp/prefix/share" ] || fail "bootstrap install retained a share tree"
[ ! -e "$tmp/prefix/runtime" ] || fail "bootstrap install retained runtime sources"

compiler_version=$("$compiler" --version) || fail "installed compiler cannot report its version"
case "$compiler_version" in
	meh\ *) compiler_version=${compiler_version#meh } ;;
	*) fail "installed compiler reported an unexpected version" ;;
esac
manifest_name=$(sed -n 's/^[[:space:]]*"name": "\([^"]*\)".*/\1/p' "$manifest")
manifest_version=$(sed -n 's/^[[:space:]]*"latest": "\([^"]*\)".*/\1/p' "$manifest")
[ "$manifest_name" = "grimdork.net/stdlib/json" ] || fail "manifest name is incorrect"
[ "$manifest_version" = "$compiler_version" ] || fail "manifest version does not match compiler"


mkdir "$tmp/work"
(
	cd "$tmp/work"
	"$compiler" check "$root/tests/toolchain/print_ansi.meh" >/dev/null
) || {
		fail "installed manifest stdlib was rejected"
	}

echo "stage1_install_manifest_test: ok"
