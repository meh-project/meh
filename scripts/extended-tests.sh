#!/bin/sh
# Run an explicitly selected acceptance suite from the separate test checkout.
set -eu
root=${MEH_COMPILER_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
test_root=${MEH_TEST_ROOT:-$root/../meh-tests}
[ -f "$test_root/scripts/roots.sh" ] || {
	echo "error: extended test checkout missing: $test_root; set MEH_TEST_ROOT (default: compiler sibling ../meh-tests)" >&2
	exit 2
}
. "$test_root/scripts/roots.sh"
suite=${1:?usage: extended-tests.sh SUITE_PATH [ARGUMENTS...]}
shift
case "$suite" in /*|*..*) echo 'suite must be a relative path within meh-tests' >&2; exit 2 ;; esac
[ -f "$test_root/$suite" ] || { echo "error: extended suite not found: $suite" >&2; exit 2; }
IFS= read -r interpreter <"$test_root/$suite"
case "$interpreter" in *bash*) exec bash "$test_root/$suite" "$@" ;; *) exec sh "$test_root/$suite" "$@" ;; esac
