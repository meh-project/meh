#!/bin/sh
set -eu
compiler=${1:?usage: package_clean_workspace_test.sh COMPILER STDLIB}
stdlib=${2:?usage: package_clean_workspace_test.sh COMPILER STDLIB}
case "$compiler" in
	/*) ;;
	*) compiler="$(pwd)/$compiler" ;;
esac
case "$stdlib" in
	/*) ;;
	*) stdlib="$(pwd)/$stdlib" ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-pkg-clean.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

orig_plugin_dir=${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}
if [ -d "$orig_plugin_dir" ]; then
	export MEH_PLUGIN_DIR="$orig_plugin_dir"
fi
export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

mkdir -p "$tmp/app"
cat >"$tmp/app/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/ec")
	b = p.Binary("ec")
	b.Source("main.meh")
	mehk.AddProject(p)
}
EOF

cat >"$tmp/app/main.meh" <<'EOF'
@mod main

fn main()
{
	println("ok")
}
EOF

mkdir -p "$tmp/dist"

# Package for windows/x86_64 without OutputDir: workspace must not retain ec.exe
(
	cd "$tmp/app"
	"$compiler" package --static-runtime --static-stdlib -T windows/x86_64 --format zip -F --stdlib "$stdlib" -o "$tmp/dist/ec-win.zip" .
)

if [ ! -f "$tmp/dist/ec-win.zip" ]; then
	echo "FAIL: expected archive $tmp/dist/ec-win.zip" >&2
	exit 1
fi
if [ -e "$tmp/app/ec.exe" ] || [ -e "$tmp/app/ec" ]; then
	echo "FAIL: mehc package left binary behind in workspace root" >&2
	ls -la "$tmp/app" >&2
	exit 1
fi
if [ -d "$tmp/app/windows-x86_64" ]; then
	echo "FAIL: mehc package left target directory behind in workspace root" >&2
	ls -la "$tmp/app" >&2
	exit 1
fi
if ! unzip -l "$tmp/dist/ec-win.zip" | grep -q "bin/ec.exe"; then
	echo "FAIL: archive missing bin/ec.exe" >&2
	unzip -l "$tmp/dist/ec-win.zip" >&2
	exit 1
fi

echo "PASS: package_clean_workspace_test.sh"
