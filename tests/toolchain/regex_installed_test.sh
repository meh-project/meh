#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-regex-installed.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "regex_installed_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

cat >"$tmp/main.meh" <<'EOF'
@inc regex

fn main()
{
	found, e = regex.Find("[[:alpha:]]+", "123abc")
	if e != nil or found != "abc" { exit(1) }
}
EOF

absolute_compiler=$(CDPATH= cd -- "$(dirname -- "$compiler")" && pwd)/$(basename -- "$compiler")
if ! (cd "$tmp" && env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	"$absolute_compiler" check "$tmp/main.meh" >"$tmp/check.log" 2>&1); then
	cat "$tmp/check.log" >&2
	fail "compiler could not resolve embedded regex stdlib"
fi

echo "regex_installed_test: ok"
