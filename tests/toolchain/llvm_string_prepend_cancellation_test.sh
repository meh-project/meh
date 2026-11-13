#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
# Exercise LLVM's saved prepend operands; other backends lower this shape
# independently. Reuse the teardown harness's resume/cancel and raw accounting.
MEH_TEARDOWN_CASES='string-prepend string-prepend-owned' \
	sh "$root/tests/toolchain/teardown_cancellation_test.sh" "$compiler" "$stdlib" llvm
