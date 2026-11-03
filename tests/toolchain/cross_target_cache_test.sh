#!/bin/sh
# Verifies that static-library cache snapshots are isolated and restored per target.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cross-cache.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "cross_target_cache_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "self-hosted compiler not found"
project="$tmp/project"
cache="$tmp/cache"
mkdir -p "$project"
cat >"$project/mehkfile" <<'MEH'
@inc mehk

fn targets()
{
	p = mehk.Project("local/cross-cache")
	l = p.StaticLibrary("sample")
	l.Source("sample.meh")
	mehk.AddProject(p)
}
MEH
cat >"$project/sample.meh" <<'MEH'
fn Add(a:int64, b:int64) int64 { ret a + b }
MEH

build()
{
	target=$1
	log_target=$(printf '%s' "$target" | tr / _)
	status=$tmp/status
	rm -f "$status"
	MEH_CACHE_DIR="$cache"  MEHK_CACHE_REPORT="$status" \
		"$compiler" build "$project" --target "$target" --sysroot / --workers 1 >"$tmp/$log_target.log" 2>&1 || {
			cat "$tmp/$log_target.log" >&2
			fail "build failed for $target"
		}
	[ -f "$status" ] || fail "missing cache status for $target"
	cat "$status"
}

member_bytes()
{
	archive=$1
	offset=$2
	count=$3
	member=$(llvm-ar t "$archive" | sed -n '1p')
	[ -n "$member" ] || fail "archive has no object members"
	llvm-ar p "$archive" "$member" | od -An -tx1 -j "$offset" -N "$count" | tr -d ' \n'
}

expect_status()
{
	expected=$1
	target=$2
	build "$target" >/dev/null
	got=$(cat "$tmp/status")
	[ "$got" = "$expected" ] || fail "$target was '$got', expected '$expected'"
}

expect_status built darwin/arm64
[ "$(member_bytes "$project/libsample.a" 0 8)" = cffaedfe0c000001 ] || fail "Darwin arm64 archive has the wrong Mach-O header"
expect_status built linux/arm64
[ "$(member_bytes "$project/libsample.a" 0 4)" = 7f454c46 ] || fail "Linux arm64 archive is not ELF"
[ "$(member_bytes "$project/libsample.a" 18 2)" = b700 ] || fail "Linux arm64 archive has the wrong ELF machine"
expect_status cached darwin/arm64
[ "$(member_bytes "$project/libsample.a" 0 8)" = cffaedfe0c000001 ] || fail "Darwin cache restore has the wrong Mach-O header"
expect_status cached linux/arm64
[ "$(member_bytes "$project/libsample.a" 0 4)" = 7f454c46 ] || fail "Linux cache restore is not ELF"
[ "$(member_bytes "$project/libsample.a" 18 2)" = b700 ] || fail "Linux cache restore has the wrong ELF machine"

expect_status built darwin/x86_64
[ "$(member_bytes "$project/libsample.a" 0 8)" = cffaedfe07000001 ] || fail "Darwin x86_64 archive has the wrong Mach-O header"
expect_status cached darwin/x86_64

darwin_arm="$cache/build$project/darwin-arm64/libsample.entry"
darwin_x86="$cache/build$project/darwin-x86_64/libsample.entry"
linux_arm="$cache/build$project/linux-arm64/libsample.entry"
[ -f "$darwin_arm" ] && [ -f "$darwin_x86" ] && [ -f "$linux_arm" ] || fail "missing target cache snapshots"

cp "$darwin_arm" "$linux_arm"
expect_status built linux/arm64
[ "$(member_bytes "$project/libsample.a" 0 4)" = 7f454c46 ] || fail "corrupted Linux snapshot was not rebuilt as ELF"
[ "$(member_bytes "$project/libsample.a" 18 2)" = b700 ] || fail "rebuilt Linux snapshot has the wrong ELF machine"

# Linked executables and shared libraries receive the same validation as
# archive members. Deliberately exchange their Darwin snapshots and require a
# rebuild instead of a false cache hit.
exe_project="$tmp/executable"
mkdir "$exe_project"
cat >"$exe_project/main.meh" <<'MEH'
fn main() { println("cache") }
MEH

build_executable()
{
	target=$1
	rm -f "$tmp/status"
	MEH_CACHE_DIR="$cache"  MEHK_CACHE_REPORT="$tmp/status" \
		"$compiler" build "$exe_project/main.meh" -o "$exe_project/app" \
		--target "$target" --workers 1 >"$tmp/executable.log" 2>&1 || {
			cat "$tmp/executable.log" >&2
			fail "executable build failed for $target"
		}
	cat "$tmp/status"
}

[ "$(build_executable darwin/arm64)" = built ] || fail "initial arm64 executable was not built"
[ "$(build_executable darwin/x86_64)" = built ] || fail "initial x86_64 executable was not built"
exe_arm="$cache/build$exe_project/darwin-arm64/app.entry"
exe_x86="$cache/build$exe_project/darwin-x86_64/app.entry"
[ -f "$exe_arm" ] && [ -f "$exe_x86" ] || fail "missing executable cache snapshots"
cp "$exe_x86" "$exe_arm"
[ "$(build_executable darwin/arm64)" = built ] || fail "swapped arm64 executable snapshot was accepted"
[ "$(od -An -tx1 -N 8 "$exe_project/app" | tr -d ' \n')" = cffaedfe0c000001 ] || fail "arm64 executable was not rebuilt"
cp "$exe_arm" "$exe_x86"
[ "$(build_executable darwin/x86_64)" = built ] || fail "swapped x86_64 executable snapshot was accepted"
[ "$(od -An -tx1 -N 8 "$exe_project/app" | tr -d ' \n')" = cffaedfe07000001 ] || fail "x86_64 executable was not rebuilt"

shared_project="$tmp/shared"
mkdir "$shared_project"
cat >"$shared_project/mehkfile" <<'MEH'
@inc mehk

fn targets()
{
	p = mehk.Project("local/shared-cache")
	l = p.SharedLibrary("sample")
	l.Source("sample.meh")
	mehk.AddProject(p)
}
MEH
cat >"$shared_project/sample.meh" <<'MEH'
fn Add(a:int64, b:int64) int64 { ret a + b }
MEH

build_shared()
{
	target=$1
	rm -f "$tmp/status"
	MEH_CACHE_DIR="$cache"  MEHK_CACHE_REPORT="$tmp/status" \
		"$compiler" build "$shared_project" --target "$target" \
		--workers 1 >"$tmp/shared.log" 2>&1 || {
			cat "$tmp/shared.log" >&2
			fail "shared-library build failed for $target"
		}
	cat "$tmp/status"
}

[ "$(build_shared darwin/arm64)" = built ] || fail "initial arm64 shared library was not built"
[ "$(build_shared darwin/x86_64)" = built ] || fail "initial x86_64 shared library was not built"
shared_arm="$cache/build$shared_project/darwin-arm64/libsample.entry"
shared_x86="$cache/build$shared_project/darwin-x86_64/libsample.entry"
[ -f "$shared_arm" ] && [ -f "$shared_x86" ] || fail "missing shared-library cache snapshots"
cp "$shared_x86" "$shared_arm"
[ "$(build_shared darwin/arm64)" = built ] || fail "swapped arm64 shared-library snapshot was accepted"
[ "$(od -An -tx1 -N 8 "$shared_project/libsample.dylib" | tr -d ' \n')" = cffaedfe0c000001 ] || fail "arm64 shared library was not rebuilt"
cp "$shared_arm" "$shared_x86"
[ "$(build_shared darwin/x86_64)" = built ] || fail "swapped x86_64 shared-library snapshot was accepted"
[ "$(od -An -tx1 -N 8 "$shared_project/libsample.dylib" | tr -d ' \n')" = cffaedfe07000001 ] || fail "x86_64 shared library was not rebuilt"

printf 'unrelated\n' >"$exe_project/foreign"
if MEH_CACHE_DIR="$tmp/foreign-cache"  \
	"$compiler" build "$exe_project/main.meh" -o "$exe_project/foreign" \
	--target darwin/arm64 --workers 1 >"$tmp/foreign.log" 2>&1
then
	fail "unrelated existing output reported success"
fi

# The last shared build is x86_64. Asking install to treat that explicit,
# already-built path as arm64 must fail before it copies anything.
if MEH_CACHE_DIR="$cache"  \
	"$compiler" install "$shared_project" -o "$shared_project/libsample.dylib" \
	--prefix "$tmp/install" --target darwin/arm64 \
	>"$tmp/install.log" 2>&1
then
	fail "explicit install accepted an incompatible artifact"
fi
[ ! -e "$tmp/install/lib/libsample.dylib" ] || fail "incompatible explicit artifact was installed"

MEH_CACHE_DIR="$tmp/multi-cache"  \
	"$compiler" build "$project" --target darwin/arm64,linux/arm64 \
	--sysroot / --workers 1 --force >"$tmp/multi.log" 2>&1 || {
	cat "$tmp/multi.log" >&2
	fail "multi-target build failed"
}
[ "$(member_bytes "$project/libsample-darwin-arm64.a" 0 8)" = cffaedfe0c000001 ] || \
	fail "multi-target Darwin archive has the wrong Mach-O header"
[ "$(member_bytes "$project/libsample-linux-arm64.a" 0 4)" = 7f454c46 ] || \
	fail "multi-target Linux archive is not ELF"

custom="$tmp/custom.a"
MEH_CACHE_DIR="$tmp/multi-output-cache"  \
	"$compiler" build "$project" --target darwin/arm64,linux/arm64 \
	--sysroot / --workers 1 --force -o "$custom" >"$tmp/multi-output.log" 2>&1 || {
	cat "$tmp/multi-output.log" >&2
	fail "multi-target explicit output build failed"
}
[ -f "$tmp/custom-darwin-arm64.a" ] || fail "multi-target build missed the explicit Darwin output"
[ -f "$tmp/custom-linux-arm64.a" ] || fail "multi-target build missed the explicit Linux output"

if MEH_CACHE_DIR="$tmp/duplicate-cache"  \
	"$compiler" build "$project" --target darwin/arm64,macos/arm64 \
	--sysroot / --workers 1 --force >"$tmp/duplicate.log" 2>&1
then
	fail "duplicate canonical targets were accepted"
fi
grep -q "duplicate target 'macos/arm64'" "$tmp/duplicate.log" || \
	fail "duplicate target failure was not actionable"

echo "cross target cache isolation: ok"
