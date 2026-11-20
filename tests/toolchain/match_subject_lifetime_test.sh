#!/bin/sh
set -eu
compiler=${1:?usage: match_subject_lifetime_test.sh COMPILER}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}"/meh-match-lifetime.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"
	else printf 'Match lifetime artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
backends=llvm
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) backends='native llvm' ;; esac
printf 'match subject lifetime ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in $backends; do
	selected=''; if [ "$backend" = llvm ]; then selected=llvm; fi
	for mode in none address; do
		set --; if [ "$mode" != none ]; then set -- "--sanitize=$mode"; fi
		if ! env MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmp/$backend-$mode-cache" \
			"$timeout" -k 5 150 "$compiler" build "$root/tests/toolchain/fixtures/match_subject_lifetime.meh" \
			--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force "$@" -o "$tmp/program" > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2; exit 1
		fi
		env MEH_LEAK=1 ASAN_OPTIONS=halt_on_error=1 "$timeout" -k 5 30 "$tmp/program" key > "$tmp/stdout" 2> "$tmp/stderr" || {
			cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1;
		}
		cmp "$tmp/expected.stdout" "$tmp/stdout"
		cmp "$tmp/expected.stderr" "$tmp/stderr"
		printf 'match lifetime: %s %s passed with zero leaks\n' "$backend" "$mode"
	done
done
