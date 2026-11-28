#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: windows_path_policy_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-windows-path-policy.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'Windows path policy artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/winpath"
# Run the actual lexical policy on the host. The native absolute-path
# operation is exercised by the Windows AMD64 executable fixture.
sed -e 's/^@mod os$/@mod winpath/' -e 's/ret windowsFullPath(path)/ret path, nil/' \
	"$stdlib/os/path_windows_x86_64.meh" > "$work/winpath/path.meh"
cat > "$work/main.meh" <<'MEH'
@inc ./winpath
@inc test

fn testWindowsPathPolicy(t:test.Tester)
{
	t.expect(winpath.IsAbs("C:\\dir"), "drive-rooted path")
	t.expect(!winpath.IsAbs("C:dir") and !winpath.IsAbs("\\dir"), "drive-relative paths")
	t.expect(winpath.IsAbs("\\\\server\\share") and winpath.IsAbs("\\\\?\\UNC\\server\\share\\dir"), "UNC volumes")
	t.expect(!winpath.IsAbs("\\\\server"), "incomplete UNC volume")
	t.equalStr(winpath.Dir("C:\\"), "C:\\", "drive root is its own parent")
	t.equalStr(winpath.Base("C:\\src/mèh 雪.meh\\"), "mèh 雪.meh", "mixed separators in basename")
	t.equalStr(winpath.Ext("C:\\dotted.dir\\.profile"), "", "dotfile extension")
	t.equalStr(winpath.PathJoin("C:", "file"), "C:file", "drive-relative join")
	t.equalStr(winpath.PathJoin("C:\\src\\", "file"), "C:\\src\\file", "windows separator join")
	t.equalStr(winpath.FromSlash(winpath.PathJoin(winpath.Dir("//?/Z:/src/os/signal.meh"), "asm/signal.s")),
		"\\\\?\\Z:\\src\\os\\asm\\signal.s", "verbatim drive asset path")
	t.equalStr(winpath.FromSlash(winpath.PathJoin(winpath.Dir("//?/UNC/server/share/os/signal.meh"), "asm/signal.s")),
		"\\\\?\\UNC\\server\\share\\os\\asm\\signal.s", "verbatim UNC asset path")
	t.equalStr(winpath.Clean("C:/dir/../build"), "C:\\build", "clean drive path")
	t.equalStr(winpath.Clean("C:\\..\\.."), "C:\\", "clean stays within drive")
	t.equalStr(winpath.Clean("\\\\server\\share\\..\\file"), "\\\\server\\share\\file", "clean stays within UNC share")
	t.equalStr(winpath.Clean("\\\\?\\C:\\a\\..\\b"), "\\\\?\\C:\\a\\..\\b", "preserve verbatim path")
	directory, file = winpath.SplitPath("C:relative")
	t.expect(directory == "C:" and file == "relative", "drive-relative split")
	directory, file = winpath.SplitPath("C:\\a/b")
	t.expect(directory == "C:\\a/" and file == "b", "split preserves spelling")
	relative, e = winpath.Rel("C:\\Cache\\bin", "c:/cache/obj/main")
	t.expect(e == nil and relative == "..\\obj\\main", "relative path on same drive")
	relative, e = winpath.Rel("\\\\server\\share", "\\\\SERVER\\SHARE\\x")
	t.expect(e == nil and relative == "x", "relative path from UNC root")
	_, e = winpath.Rel("C:\\a", "D:\\a")
	t.expect(e != nil, "reject different volumes")
	_, e = winpath.Rel("C:\\a", "C:a")
	t.expect(e != nil, "reject different roots")
}
MEH
MEH_CACHE_DIR="$work/cache" "$compiler" test "$work/main.meh" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib -o "$work/path-test"
