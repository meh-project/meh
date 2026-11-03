#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export MEH_CACHE_DIR="$tmp/cache"

run_fixture() {
	name=$1
	# Isolate imports from same-named fixtures such as process.meh.
	cp "$root/tests/toolchain/$name.meh" "$tmp/$name.meh"
	"$root/mehc/mehc" build "$tmp/$name.meh" -o "$tmp/$name" --force >/dev/null
	"$tmp/$name" 2>"$tmp/errors"
	if [ -s "$tmp/errors" ]; then cat "$tmp/errors" >&2; exit 1; fi
}

run_fixture shell_descriptors
run_fixture process_config
run_fixture process_module
run_fixture fs_glob
run_fixture event_poll
run_fixture linedit_core
run_fixture shell_expand
"$root/tests/toolchain/terminal_state_test.sh"

# Filesystem expansion lives only in fs.Glob; the shell wrapper was removed.
cat >"$tmp/removed_glob.meh" <<'MEH'
@inc shell
fn main() { _, _ = shell.ExpandGlob("*") }
MEH
if  "$root/mehc/mehc" check "$tmp/removed_glob.meh" >"$tmp/rejection" 2>&1; then
	echo 'removed shell.ExpandGlob API still compiles' >&2
	exit 1
fi
if ! grep -Eq "unknown function 'shell.ExpandGlob'|module 'shell' has no function 'ExpandGlob'" "$tmp/rejection"; then
	cat "$tmp/rejection" >&2
	exit 1
fi
