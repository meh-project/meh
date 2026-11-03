#!/bin/sh
# A self-build must use the checkout stdlib even when its driver is installed.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-compiler-stdlib.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/installed/bin" "$work/project/mehc"
cp "$compiler" "$work/installed/bin/mehc"
cp -R "$root/stdlib" "$work/installed/stdlib"
for module in "$work/installed/stdlib"/*; do
	[ -d "$module" ] || continue
	printf '{"name":"grimdork.net/stdlib/%s","latest":"v0.71.0"}\n' "$(basename "$module")" >"$module/manifest.json"
done
# Keep module discovery valid but make use of the old installed AES fatal.
printf '@mod crypto\nfn StaleInstalledStandardLibrarySelected() { invalidInstalledAESSource() }\n' >"$work/installed/stdlib/crypto/aesgcm.meh"
ln -s "$root/stdlib" "$work/project/stdlib"
cat >"$work/project/mehc/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("test/compiler-stdlib")
	b = p.Binary("probe")
	b.Source(".")
	mehk.AddProject(p)
}
MEH
cat >"$work/project/mehc/main.meh" <<'MEH'
@inc crypto
@inc io
interface Reader { fn ready() bool }
class LocalReader { fn ready() bool { ret true } }
class ByteReader
{
	done:bool
	fn read(data:[]byte) int64, error
	{
		if self.done or len(data) == 0 { ret 0, nil }
		self.done = true
		data[0] = 42
		ret 1, nil
	}
}
fn main()
{
	// A local Reader must coexist with the shared provider's io.Reader.
	reader:Reader = new LocalReader
	if !reader.ready() { exit(2) }
	contents, readError = io.ReadAll(new ByteReader)
	if readError != nil or len(contents) != 1 or contents[0] != 42 { exit(3) }
	sealed = crypto.AESGCMSeal(bytes(16), bytes(12), bytes(0), bytes(16))
	if len(sealed) != 32 { exit(1) }
	plain, err = crypto.AESGCMOpen(bytes(16), bytes(12), bytes(0), sealed)
	if err != nil or len(plain) != 16 { exit(1) }
	println("checkout shared AES-GCM works")
}
MEH
# The relocated driver must find its stale sibling stdlib before the cwd.
# No --stdlib override: this is precisely the ordinary self-build route.
CC="$work/no-c-compiler" CXX="$work/no-cxx-compiler" MEH_CACHE_DIR="$work/cache" "$work/installed/bin/mehc" build "$work/project/mehc" \
	--force >"$work/build.log" 2>&1 || { cat "$work/build.log" >&2; exit 1; }
"$work/project/mehc/probe"
# Also require native AES in the shared image, not just its source tree.
case $(uname -s) in Darwin) suffix=dylib ;; *) suffix=so ;; esac
nm "$work/project/mehc/libmeh_std.$suffix" | grep -q 'cryptoAESGCMNative' || {
	echo 'shared standard library lacks native AES-GCM' >&2; exit 1;
}
echo 'compiler checkout standard-library selection passed'
