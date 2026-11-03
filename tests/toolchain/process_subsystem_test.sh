#!/bin/sh
# Run one coordinated pure-process matrix against an immutable full stdlib.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_subsystem_test.sh COMPILER FROZEN_STDLIB CACHE_DIR}
stdlib=${2:?usage: process_subsystem_test.sh COMPILER FROZEN_STDLIB CACHE_DIR}
cache=${3:?usage: process_subsystem_test.sh COMPILER FROZEN_STDLIB CACHE_DIR}
case "$stdlib" in */stdlib) source_root=${stdlib%/stdlib} ;; *) echo 'Frozen stdlib must be named stdlib under its source root' >&2; exit 1 ;; esac
export MEH_PROCESS_CACHE_DIR="$cache"
export MEH_PROCESS_FROZEN_STDLIB=1
for name in process_policy process_spawn_fds process_spawn_resources process_spawn_inputs process_measured_timeout process_timeout_arithmetic process_capture_abort process_public_guards; do
 printf 'Process subsystem: %s\n' "$name"
 case "$name" in
 process_policy) "$root/tests/toolchain/${name}_test.sh" "$compiler" "$stdlib" "$cache" ;;
 process_spawn_fds) "$root/tests/toolchain/${name}_test.sh" "$compiler" "$stdlib" "$source_root" "$cache" ;;
 *) "$root/tests/toolchain/${name}_test.sh" "$compiler" "$stdlib" ;;
 esac
done
