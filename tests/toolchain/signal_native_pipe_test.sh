#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
# Reuse the real Meh boundary fixture and its isolated module setup.
MEH_SIGNAL_FIXTURE_CASES=native-pipe sh "$root/tests/toolchain/signal_registration_test.sh" "$@"
