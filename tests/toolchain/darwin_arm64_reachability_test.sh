#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-reachability.XXXXXX")
cleanup() {
	result=$?
	if (( result == 0 )); then rm -rf "$tmp"; else printf 'reachability test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
printf 'reachability edges ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in '' llvm; do
	name=${backend:-direct}
	if ! MEH_BACKEND="$backend" MEH_ARM64_PIPELINE=neon MEH_CACHE_DIR="$tmp/cache" \
		"$timeout_bin" -k 5 180 "$compiler" build "$root/tests/toolchain/fixtures/arm64_reachability_edges.meh" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -Obalanced --force \
		-o "$tmp/$name" > "$tmp/$name.build.log" 2>&1; then cat "$tmp/$name.build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/$name" > "$tmp/$name.stdout" 2> "$tmp/$name.stderr"; then
		cat "$tmp/$name.stdout" "$tmp/$name.stderr" >&2
		exit 1
	fi
	cmp "$tmp/expected.stdout" "$tmp/$name.stdout"
	cmp "$tmp/expected.stderr" "$tmp/$name.stderr"
done
printf 'reachability: late interface targets, function values, global initialisation and destruction pass\n'
