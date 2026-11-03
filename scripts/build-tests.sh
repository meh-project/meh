#!/bin/sh
# Builds every registered test program in parallel. The manifest is one
# `mehc build <source> -o <output> --force` command per line (absolute paths);
# xargs keeps one build per CPU core in flight and the step fails the build if
# any program fails to link. The compiler binary itself is the just-built one.
set -eu
manifest="$1"
[ -s "$manifest" ] || exit 0
nprocs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
if ! cat "$manifest" | xargs -P "$nprocs" -L 1 sh -c 'exec "$@"' sh; then
	echo "error: one or more test programs failed to build" >&2
	exit 1
fi
