#!/bin/sh
set -eu
compiler=${1:?usage: interface_list_dispatch_test.sh COMPILER STDLIB}
stdlib=${2:?usage: interface_list_dispatch_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-list-dispatch.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'interface list dispatch ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in darwin-arm64 llvm; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" \
		build "$root/tests/toolchain/fixtures/interface_list_dispatch/main.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		exit 1
	fi
	if MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then :
	else
		rc=$?
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "interface_list_dispatch_test: $backend exited $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		exit 1
	fi
done
echo 'interface_list_dispatch_test: local, field and global callback lists and interface lists match LLVM'
