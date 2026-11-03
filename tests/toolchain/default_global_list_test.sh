#!/bin/sh
set -eu
compiler=${1:?usage: default_global_list_test.sh COMPILER STDLIB}
stdlib=${2:?usage: default_global_list_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || exit 1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-default-global-list.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
printf 'default global lists ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in darwin-arm64 llvm; do
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" \
		build "$root/tests/toolchain/fixtures/default_global_list/main.meh" --stdlib "$stdlib" \
		--runtime full --static-runtime --static-stdlib --force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		exit 1
	fi
	if MEH_LEAK=1 "$timeout" -k 2 10 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then :
	else
		rc=$?
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "default_global_list_test: $backend exited $rc" >&2
		exit 1
	fi
	if ! cmp "$tmp/expected.stdout" "$tmp/$backend.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "default_global_list_test: $backend output or leak report differs" >&2
		exit 1
	fi
done
for kind in inferred scalar record list operator constant; do
	case "$kind" in
	inferred) printf 'mut Value = nil\n'; expected='requires a declared type for nil' ;;
	scalar) printf 'mut Value:int64 = nil\n'; expected='cannot initialise global' ;;
	record) printf 'struct Record { value:int64 }\nmut Value:Record = nil\n'; expected='cannot initialise global' ;;
	list) printf 'mut Value:[]int64 = [nil]\n'; expected='list literal element is nil, expected int64' ;;
	operator) printf 'mut Value:bool = nil == nil\n'; expected='requires a constant value' ;;
	constant) printf 'const Value:string = nil\n'; expected='requires a constant value' ;;
	esac > "$tmp/$kind.meh"
	printf 'fn main() {}\n' >> "$tmp/$kind.meh"
	if "$compiler" check "$tmp/$kind.meh" --stdlib "$stdlib" > "$tmp/$kind.log" 2>&1; then
		echo "default_global_list_test: accepted invalid $kind nil initialiser" >&2; exit 1
	fi
	grep -q "$expected" "$tmp/$kind.log" || { cat "$tmp/$kind.log" >&2; exit 1; }
done
echo 'default_global_list_test: mutable global defaults, aliases and explicit initialisers match across backends'
