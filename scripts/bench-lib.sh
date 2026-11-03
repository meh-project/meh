#!/bin/sh
# Call with the compiler checkout root before accessing benchmark fixtures.
bench_require_root() {
	MEH_BENCH_ROOT=${MEH_BENCH_ROOT:-$1/../meh-bench}
	if [ ! -d "$MEH_BENCH_ROOT/darwin-arm64" ] || [ ! -d "$MEH_BENCH_ROOT/selfhost" ]; then
		printf 'error: benchmark checkout missing: %s; set MEH_BENCH_ROOT\n' "$MEH_BENCH_ROOT" >&2
		return 1
	fi
	MEH_BENCH_ROOT=$(CDPATH= cd -- "$MEH_BENCH_ROOT" && pwd -P)
	export MEH_BENCH_ROOT
}
