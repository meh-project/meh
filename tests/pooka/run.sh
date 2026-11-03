#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-pooka.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'POOKA test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-native}
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$root/tests/pooka/verify.meh" \
		--stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/$name" --force > "$tmp/$name.log" 2>&1; then
		cat "$tmp/$name.log" >&2; exit 1
	fi
	"$timeout_bin" -k 5 30 "$tmp/$name" "$tmp"
	if [[ -n ${ENNUI_SDK:-} ]]; then
		ruby "$root/tests/pooka/sdk_link.rb" "$tmp"
	fi
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$root/tests/pooka/limits.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/$name-limits" --force > "$tmp/$name-limits.log" 2>&1; then
		cat "$tmp/$name-limits.log" >&2; exit 1
	fi
	if ! MEH_LEAK=1 "$timeout_bin" -k 5 120 "$tmp/$name-limits" > "$tmp/$name-limits.stdout" 2> "$tmp/$name-limits.stderr"; then
		cat "$tmp/$name-limits.stdout" "$tmp/$name-limits.stderr" >&2; exit 1
	fi
	cat "$tmp/$name-limits.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
	cmp "$tmp/expected-leaks" "$tmp/$name-limits.stderr"
	# Tracking hundreds of thousands of live records dominates the boundary
	# test. Check their format limits separately from the small zero-leak gate.
	if ! MEH_LEAK=0 "$timeout_bin" -k 5 120 "$tmp/$name-limits" large > "$tmp/$name-large.stdout" 2> "$tmp/$name-large.stderr"; then
		cat "$tmp/$name-large.stdout" "$tmp/$name-large.stderr" >&2; exit 1
	fi
	cat "$tmp/$name-large.stdout"
	[[ ! -s $tmp/$name-large.stderr ]]
done
mkdir "$tmp/unit"
cp "$root/stdlib/object/pooka/"*.meh "$tmp/unit/"
cp "$root/tests/pooka/unit/main.meh" "$tmp/unit/main.meh"
for backend in '' llvm; do
	name=${backend:-native}
	MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/unit" \
		--stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/$name-unit" --force \
		> "$tmp/$name-unit.log" 2>&1 || { cat "$tmp/$name-unit.log" >&2; exit 1; }
	"$timeout_bin" -k 5 30 "$tmp/$name-unit"
done
for tool in mob mld; do
	MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$root/tools/$tool/main.meh" \
		--stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/$tool" --force \
		> "$tmp/$tool.log" 2>&1 || { cat "$tmp/$tool.log" >&2; exit 1; }
done
"$tmp/mob" "$tmp/object-0.pook" > "$tmp/inspection"
rg -q 'POOK version 1 variant 0' "$tmp/inspection"
"$tmp/mob" roundtrip "$tmp/object-0.pook" "$tmp/roundtrip.pook"
cmp "$tmp/object-0.pook" "$tmp/roundtrip.pook"
"$tmp/mld" --entry Entry --abi 1 -o "$tmp/linked.encl" "$tmp/object-0.pook" "$tmp/object-1.pook"
cmp "$tmp/exit.encl" "$tmp/linked.encl"
for layout in 1 2; do
	"$tmp/mob" "$tmp/layout-$layout.pook" > "$tmp/inspection"
	rg -q "POOK version 1 variant $layout" "$tmp/inspection"
	"$tmp/mld" --entry Entry --abi 1 -o "$tmp/layout-$layout.encl" "$tmp/layout-$layout.pook" "$tmp/object-1.pook"
	cmp "$tmp/exit.encl" "$tmp/layout-$layout.encl"
done
"$tmp/mob" "$tmp/linked.encl" > "$tmp/encl-inspection"
rg -q '^ENCL version 1 ' "$tmp/encl-inspection"
"$tmp/mld" --entry Entry --abi 1 -o "$tmp/linked-data.encl" "$tmp/data-object-0.pook" "$tmp/data-object-1.pook"
cmp "$tmp/data.encl" "$tmp/linked-data.encl"
"$tmp/mob" "$tmp/linked-data.encl" > "$tmp/encl-inspection"
rg -q '^ENCL version 2 ' "$tmp/encl-inspection"
rg -q '^fixup: ' "$tmp/encl-inspection"
for size in 4092 4096 4100; do
	"$tmp/mld" --format encl3 --entry Entry --abi 4 --build-id test-id \
		-o "$tmp/chunked-$size-linked.encl" "$tmp/chunked-$size.pook"
	cmp "$tmp/chunked-$size.encl" "$tmp/chunked-$size-linked.encl"
	"$tmp/mob" "$tmp/chunked-$size-linked.encl" > "$tmp/encl-inspection"
	rg -q '^ENCL version 3 ' "$tmp/encl-inspection"
	rg -q 'build-identity: 7 bytes hex=746573742d6964' "$tmp/encl-inspection"
done
if "$tmp/mld" --format encl3 --entry Entry --abi 4 -o "$tmp/no-id.encl" \
	"$tmp/chunked-4092.pook" > "$tmp/no-id.log" 2>&1; then
	echo 'mld accepted missing ENCL build identity' >&2; exit 1
fi
rg -q 'build identity must be nonempty' "$tmp/no-id.log"
[[ ! -e $tmp/no-id.encl ]] || exit 1
if "$tmp/mld" -o "$tmp/linked.encl" "$tmp/object-0.pook" > "$tmp/existing.log" 2>&1; then
	echo 'mld replaced an existing output' >&2; exit 1
fi
cmp "$tmp/exit.encl" "$tmp/linked.encl"
printf 'mob inspection/round-trip and mld linking pass\n'
if [[ -n ${ENNUI_ROOT:-} ]]; then
	mkdir -p "$tmp/loader/userspace" "$tmp/loader/abi"
	cp "$ENNUI_ROOT/src/userspace/encl.meh" "$tmp/loader/userspace/encl.meh"
	cp "$ENNUI_ROOT/abi/contract.meh" "$tmp/loader/abi/contract.meh"
	cp "$root/tests/pooka/loader.meh" "$tmp/loader/main.meh"
	printf '@inc mehk\nfn targets() {}\n' > "$tmp/loader/mehkfile"
	MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/loader/main.meh" \
		--stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/loader-check" --force \
		> "$tmp/loader.log" 2>&1 || { cat "$tmp/loader.log" >&2; exit 1; }
	"$tmp/loader-check" "$tmp/linked.encl" "$tmp/data.encl"
fi
