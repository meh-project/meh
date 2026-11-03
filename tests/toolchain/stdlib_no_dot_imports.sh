#!/bin/sh
set -eu

stdlib_root=$1

fail()
{
	echo "stdlib_no_dot_imports: $*" >&2
	exit 1
}

dot_imports=$(find "$stdlib_root" -type f -name '*.meh' -exec grep -nH '^@dot ' {} + || true)
if [ -n "$dot_imports" ]; then
	fail "standard-library modules use @dot:\n$dot_imports"
fi

echo "stdlib_no_dot_imports: ok"
