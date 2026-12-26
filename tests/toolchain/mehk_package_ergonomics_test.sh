#!/bin/sh
set -eu

MEHC="${1:-./mehc}"
STDLIB="${2:-./stdlib}"

if [ -z "${MEH_PLUGIN_DIR:-}" ]; then
	if [ -n "${XDG_CACHE_HOME:-}" ] && [ -d "$XDG_CACHE_HOME/meh/plugins" ]; then
		export MEH_PLUGIN_DIR="$XDG_CACHE_HOME/meh/plugins"
	elif [ -d "$HOME/.cache/meh/plugins" ]; then
		export MEH_PLUGIN_DIR="$HOME/.cache/meh/plugins"
	fi
fi

ROOT="${TMPDIR:-/tmp/meh-build}/mehk-package-ergonomics-test.$$"
rm -rf "$ROOT"
mkdir -p "$ROOT/proj/include/sub" "$ROOT/bad-data/include" "$ROOT/bad-link" "$ROOT/cache" "$ROOT/extract-tgz" "$ROOT/extract-zip" "$ROOT/extract-win" "$ROOT/inst"
trap 'rm -rf "$ROOT"' EXIT

export TMPDIR="$ROOT"
export MEH_CACHE_DIR="$ROOT/cache"
export XDG_CACHE_HOME="$ROOT/cache"

cat >"$ROOT/proj/include/sub/foo.h" <<'EOF'
#define EC_FOO 42
EOF

cat >"$ROOT/proj/LICENSE" <<'EOF'
MIT License
EOF

cat >"$ROOT/proj/main.meh" <<'EOF'
@mod main
@inc mem
@inc os

fn main()
{
	active = "false"
	if mem.Active()
	{
		active = "true"
	}
	println("arena=" + active)
}
EOF

cat >"$ROOT/proj/mehkfile" <<'EOF'
@mod mehkfile
@inc mehk

p:mehk.Project = nil

fn targets()
{
	p = mehk.Project("example.com/ec/proj")
	b = p.Binary("ec").Source("main.meh")
	b.Optimisation("release", "aggressive")
	b.Memory("release", "arena")
	b.Memory("debug", "arc")
	b.StaticRuntime()
	b.StaticStdlib()
	b.Symlink("ecp", "--ecp")
	b.Symlink("ecup", "--ecup", "--mode=fast")
	b.Symlink("ecc")
	p.Data("include", "share/ec/include")
	p.Data("LICENSE", "share/ec/LICENSE")
	mehk.AddProject(p)
}
EOF

# 1. Verify mehc plan reports declared memory, optimisation, symlinks and data.
plan_rel=$("$MEHC" plan --json --stdlib "$STDLIB" "$ROOT/proj")
printf '%s\n' "$plan_rel" | grep -q '"memory":{"value":"arena","origin":"declared"}'
printf '%s\n' "$plan_rel" | grep -q '"optimisation":{"value":"aggressive","origin":"declared"}'
printf '%s\n' "$plan_rel" | grep -q '"symlinks":\["ecp","ecup","ecc"\]'
printf '%s\n' "$plan_rel" | grep -q '"symlinkArgs":{"ecp":\["--ecp"\],"ecup":\["--ecup","--mode=fast"\]}'
printf '%s\n' "$plan_rel" | grep -q '"source":"include","destination":"share/ec/include"'

plan_dbg=$("$MEHC" plan --json --profile debug --stdlib "$STDLIB" "$ROOT/proj")
printf '%s\n' "$plan_dbg" | grep -q '"memory":{"value":"arc","origin":"declared"}'

plan_ovr=$("$MEHC" plan --json --override --memory=arc --stdlib "$STDLIB" "$ROOT/proj")
printf '%s\n' "$plan_ovr" | grep -q '"memory":{"value":"arc","origin":"command-line"}'

# 2. Package host tgz using mehkfile declarations (arena + static + symlinks + data).
"$MEHC" package --stdlib "$STDLIB" --format tgz -F -o "$ROOT/out-host.tgz" "$ROOT/proj"
if [ -e "$ROOT/proj/ec" ] || [ -e "$ROOT/proj/ecp" ] || [ -e "$ROOT/proj/ecup" ]; then
	echo "FAIL: host mehc package left artifacts in project root"
	exit 1
fi
tar -xzf "$ROOT/out-host.tgz" -C "$ROOT/extract-tgz"
out=$("$ROOT/extract-tgz/proj/bin/ec")
if [ "$out" != "arena=true" ]; then
	echo "FAIL: expected arena=true from packaged binary, got '$out'"
	exit 1
fi
if [ ! -L "$ROOT/extract-tgz/proj/bin/ecp" ] || [ "$(readlink "$ROOT/extract-tgz/proj/bin/ecp")" != "ec" ]; then
	echo "FAIL: missing or invalid ecp symlink in tgz"
	exit 1
fi
if [ ! -L "$ROOT/extract-tgz/proj/bin/ecup" ] || [ "$(readlink "$ROOT/extract-tgz/proj/bin/ecup")" != "ec" ]; then
	echo "FAIL: missing or invalid ecup symlink in tgz"
	exit 1
fi
out_alias=$("$ROOT/extract-tgz/proj/bin/ecp")
if [ "$out_alias" != "arena=true" ]; then
	echo "FAIL: running ecp symlink failed, got '$out_alias'"
	exit 1
fi
if [ "$(cat "$ROOT/extract-tgz/proj/share/ec/include/sub/foo.h")" != "#define EC_FOO 42" ]; then
	echo "FAIL: bundled data directory missing or corrupt in tgz"
	exit 1
fi
if [ "$(cat "$ROOT/extract-tgz/proj/share/ec/LICENSE")" != "MIT License" ]; then
	echo "FAIL: bundled data file missing or corrupt in tgz"
	exit 1
fi
if [ -e "$ROOT/extract-tgz/proj/lib/libmeh_runtime.dylib" ] || [ -e "$ROOT/extract-tgz/proj/lib/libmeh_stdlib.dylib" ]; then
	echo "FAIL: static runtime/stdlib declarations still staged shared libraries"
	exit 1
fi

# 3. Override memory mode to arc via CLI flags and package as zip (symlinks preserved with -y).
"$MEHC" package --stdlib "$STDLIB" --override -O aggressive --memory=arc --static-runtime --static-stdlib --format zip -F -o "$ROOT/out-arc.zip" "$ROOT/proj"
unzip -q "$ROOT/out-arc.zip" -d "$ROOT/extract-zip"
out_arc=$("$ROOT/extract-zip/proj/bin/ec")
if [ "$out_arc" != "arena=false" ]; then
	echo "FAIL: expected arena=false with --override --memory=arc, got '$out_arc'"
	exit 1
fi
if [ ! -L "$ROOT/extract-zip/proj/bin/ecp" ] || [ "$(readlink "$ROOT/extract-zip/proj/bin/ecp")" != "ec" ]; then
	echo "FAIL: zip archive did not preserve ecp symlink"
	exit 1
fi

# 4. Verify mehc install handles symlinks + data atomically (including idempotent reinstall).
"$MEHC" install --stdlib "$STDLIB" --prefix "$ROOT/inst" "$ROOT/proj"
"$MEHC" install --stdlib "$STDLIB" --prefix "$ROOT/inst" "$ROOT/proj"
if [ ! -L "$ROOT/inst/bin/ecp" ] || [ "$(readlink "$ROOT/inst/bin/ecp")" != "ec" ]; then
	echo "FAIL: mehc install did not publish ecp symlink"
	exit 1
fi
if [ "$(cat "$ROOT/inst/share/ec/include/sub/foo.h")" != "#define EC_FOO 42" ]; then
	echo "FAIL: mehc install did not publish p.Data tree"
	exit 1
fi

# 5. Cross-package windows/x86_64 zip: verify .cmd shims, data, and clean project root.
"$MEHC" package --stdlib "$STDLIB" -T windows/x86_64 -O aggressive --memory=arena --static-runtime --static-stdlib --format zip -F -o "$ROOT/out-win.zip" "$ROOT/proj"
if [ -e "$ROOT/proj/ec.exe" ] || [ -e "$ROOT/proj/ecp.cmd" ]; then
	echo "FAIL: windows mehc package left artifacts in project root"
	exit 1
fi
unzip -q "$ROOT/out-win.zip" -d "$ROOT/extract-win"
if [ ! -f "$ROOT/extract-win/proj/bin/ec.exe" ]; then
	echo "FAIL: missing bin/ec.exe in windows zip"
	exit 1
fi
if [ ! -f "$ROOT/extract-win/proj/bin/ecp.cmd" ] || ! grep -q '@"%~dp0ec.exe" --ecp %\*' "$ROOT/extract-win/proj/bin/ecp.cmd"; then
	echo "FAIL: missing or invalid bin/ecp.cmd shim in windows zip"
	exit 1
fi
if [ ! -f "$ROOT/extract-win/proj/bin/ecup.cmd" ] || ! grep -q '@"%~dp0ec.exe" --ecup --mode=fast %\*' "$ROOT/extract-win/proj/bin/ecup.cmd"; then
	echo "FAIL: missing or invalid bin/ecup.cmd shim in windows zip"
	exit 1
fi
if [ ! -f "$ROOT/extract-win/proj/bin/ecc.cmd" ] || ! grep -q '@"%~dp0ec.exe" %\*' "$ROOT/extract-win/proj/bin/ecc.cmd"; then
	echo "FAIL: missing or invalid bin/ecc.cmd shim in windows zip"
	exit 1
fi
if [ "$(cat "$ROOT/extract-win/proj/share/ec/include/sub/foo.h")" != "#define EC_FOO 42" ]; then
	echo "FAIL: missing bundled data directory in windows zip"
	exit 1
fi

# 6. Negative validation tests: reject path traversal in p.Data and b.Symlink.
cp "$ROOT/proj/main.meh" "$ROOT/bad-data/main.meh"
cp "$ROOT/proj/include/sub/foo.h" "$ROOT/bad-data/include/foo.h"
cat >"$ROOT/bad-data/mehkfile" <<'EOF'
@mod mehkfile
@inc mehk

p:mehk.Project = nil

fn targets()
{
	p = mehk.Project("example.com/ec/bad-data")
	p.Binary("ec").Source("main.meh")
	p.Data("include", "../escape")
	mehk.AddProject(p)
}
EOF
if "$MEHC" plan --stdlib "$STDLIB" "$ROOT/bad-data" >/dev/null 2>&1; then
	echo "FAIL: expected p.Data traversal to fail"
	exit 1
fi

cp "$ROOT/proj/main.meh" "$ROOT/bad-link/main.meh"
cat >"$ROOT/bad-link/mehkfile" <<'EOF'
@mod mehkfile
@inc mehk

p:mehk.Project = nil

fn targets()
{
	p = mehk.Project("example.com/ec/bad-link")
	b = p.Binary("ec").Source("main.meh")
	b.Symlink("../escape")
	mehk.AddProject(p)
}
EOF
if "$MEHC" plan --stdlib "$STDLIB" "$ROOT/bad-link" >/dev/null 2>&1; then
	echo "FAIL: expected b.Symlink traversal to fail"
	exit 1
fi

echo "PASS: mehk_package_ergonomics_test.sh"
