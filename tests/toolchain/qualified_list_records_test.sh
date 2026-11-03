#!/bin/sh
set -eu
compiler=${1:?usage: qualified_list_records_test.sh COMPILER STDLIB}
stdlib=${2:?usage: qualified_list_records_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-qualified-list-records.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Qualified record artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'qualified list records ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for fixture in main exact; do
	for backend in llvm darwin-arm64; do
		label="$fixture-$backend"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache" "$compiler" \
			build "$root/tests/toolchain/fixtures/qualified_list_records/$fixture.meh" --stdlib "$stdlib" \
			--runtime full --static-runtime --static-stdlib --strip never --force -o "$tmp/$label" \
			> "$tmp/$label.build.log" 2>&1; then
			cat "$tmp/$label.build.log" >&2; exit 1
		fi
		if ! MEH_LEAK=1 "$tmp/$label" > "$tmp/$label.stdout" 2> "$tmp/$label.stderr"; then
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2; exit 1
		fi
		cmp "$tmp/expected.stdout" "$tmp/$label.stdout"
		cmp "$tmp/expected.stderr" "$tmp/$label.stderr"
	done
done
printf 'Qualified records: list iteration, indexing, record/map copies and class-name collisions passed in both backends\n'
