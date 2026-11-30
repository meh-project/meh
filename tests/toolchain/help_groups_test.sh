#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-help-groups.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "help_groups: $*" >&2
	exit 1
}

compiler=${MEH_COMPILER:-$tmp/mehc}
if [ -z "${MEH_COMPILER:-}" ]; then
	[ -x "$seed" ] || fail "compiler not found: $seed"
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/cache" "$seed" build "$root/mehc" -o "$tmp/mehc" \
		--stdlib "$root/stdlib" --force >"$tmp/build.out" 2>"$tmp/build.err" || {
		cat "$tmp/build.err" >&2
		fail "could not build stage2 compiler"
	}
fi
[ -x "$compiler" ] || fail "compiler not found: $compiler"

help=$("$compiler" --help) || fail "stage2 root help failed"

heading_line()
{
	printf '%s\n' "$help" | awk -v title="$1" '$0 == title ":" { print NR; exit }'
}

command_line()
{
	printf '%s\n' "$help" | awk -v command="$1" '$1 == command { print NR; exit }'
}

assert_heading_order()
{
	previous=0
	for title in "$@"
	do
		line=$(heading_line "$title")
		[ -n "$line" ] || fail "missing heading: $title"
		[ "$line" -gt "$previous" ] || fail "heading order is wrong at: $title"
		previous=$line
	done
}

assert_command_order()
{
	previous=0
	for command in "$@"
	do
		line=$(command_line "$command")
		[ -n "$line" ] || fail "missing command: $command"
		[ "$line" -gt "$previous" ] || fail "command order is wrong at: $command"
		previous=$line
	done
}

assert_heading_order \
	"Project setup" \
	"Inspect and validate" \
	"Build and exercise" \
	"Module management" \
	"Publish" \
	"Maintain environment" \
	"Advanced scripting" \
	"Help and information"

assert_command_order \
	new init \
	check shape modules plan dump-ast emit-ir docs \
	build run testify test bench \
	module update tidy \
	install package dist \
	clean cache doctor tool \
	script script-lib \
	help version completion
if printf '%s\n' "$help" | grep -q '^Other commands:$'; then fail "command is missing a help group"; fi

cache_help=$("$compiler" cache --help) || fail "cache help failed"
tool_help=$("$compiler" tool --help) || fail "tool help failed"
printf '%s\n' "$cache_help" | grep -q '^Commands:$' || fail "cache help is not flat"
printf '%s\n' "$tool_help" | grep -q '^Commands:$' || fail "tool help is not flat"

cat >"$tmp/docs.meh" <<'EOF'
// Add joins two values.
fn Add(left:int64, right:int64) int64
{
	ret left + right
}
EOF
"$compiler" docs "$tmp/docs.meh" | grep -Fq '"name":"Add"' \
	|| fail "piped docs output missing exported function"

abi_dir="$tmp/abi"
mkdir "$abi_dir"
cat >"$abi_dir/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/meh/cliabi")
	lib = p.SharedLibrary("cliabi")
	lib.Source("cliabi.meh")
	mehk.AddProject(p)
}
EOF
cat >"$abi_dir/cliabi.meh" <<'EOF'
@mod cliabi

struct Value
{
	value:int64
}

fn ValueOf(value:Value) int64
{
	ret value.value
}
EOF
"$compiler" build --stdlib "$root/stdlib" --static-runtime --static-stdlib "$abi_dir" >"$tmp/abi-build.out" 2>"$tmp/abi-build.err" || {
	cat "$tmp/abi-build.err" >&2
	fail "could not build stage2 ABI fixture"
}
case "$(uname -s)" in
Darwin) abi_library="$abi_dir/libcliabi.dylib" ;;
*) abi_library="$abi_dir/libcliabi.so" ;;
esac
"$compiler" lib abi "$abi_library" | grep -Fq '"schema":"meh-shared-abi/v1"' \
	|| fail "piped lib abi output missing schema"
