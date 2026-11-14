#!/bin/sh
set -eu
export AMD64_ROOTED_RECURSION=1
exec sh "$(dirname "$0")/amd64_recursive_stack_test.sh" "$@"
