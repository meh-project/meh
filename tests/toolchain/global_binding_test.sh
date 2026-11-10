#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: global_binding_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-global-binding.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Global binding artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
fixture="$root/tests/toolchain/fixtures/global_binding"
cp -R "$fixture/compiled" "$tmp/project"
cp -R "$fixture/script" "$tmp/script"
cp -R "$fixture/bridge" "$tmp/bridge"
mkdir "$tmp/inc"
cp -R "$fixture/compiled/values" "$fixture/compiled/decoy" "$tmp/inc/"
export MEH_CACHE_DIR="$tmp/cache"
script_expect()
{
	if ! "$timeout" -k 2 30 "$compiler" script --stdlib "$stdlib" "$1" > "$tmp/script.log" 2>&1; then cat "$tmp/script.log" >&2; exit 1; fi
	printf '%s\n' "$2" > "$tmp/expected"
	if ! cmp -s "$tmp/expected" "$tmp/script.log"; then cat "$tmp/script.log" >&2; printf 'Unexpected script output for %s\n' "$1" >&2; exit 1; fi
}
script_expect "$fixture/script_scalar.meh" 'scalar 7'
script_expect "$tmp/script/main.meh" '100 0 false 0 0 12 5'
if ! "$timeout" -k 2 30 "$compiler" plan --stdlib "$stdlib" --json "$tmp/bridge" > "$tmp/bridge.log" 2>&1; then cat "$tmp/bridge.log" >&2; exit 1; fi
if ! grep -Fq 'example.com/audit/global-binding' "$tmp/bridge.log" || ! grep -Fq 'v1.2.3' "$tmp/bridge.log"; then cat "$tmp/bridge.log" >&2; exit 1; fi
for order in decoy-first values-first; do
	first=decoy; second=values; if [ "$order" = values-first ]; then first=values; second=decoy; fi
	printf '@mod global_binding_inc\n@inc ./%s\n@inc ./%s\n' "$first" "$second" > "$tmp/inc/main.meh"
	sed '1,3d' "$fixture/inc_shadow.meh" >> "$tmp/inc/main.meh"
	if ! "$timeout" -k 2 30 "$compiler" check "$tmp/inc/main.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1; then cat "$tmp/check.log" >&2; exit 1; fi
done
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	for order in decoy-first values-first; do
		printf 'Global binding execution: %s/%s\n' "$backend" "$order"
		if [ "$order" = decoy-first ]; then printf '@mod global_binding\n@inc ./decoy\n@inc ./values\n' > "$tmp/project/main.meh"
		else printf '@mod global_binding\n@inc ./values\n@inc ./decoy\n' > "$tmp/project/main.meh"; fi
		sed '1,3d' "$fixture/compiled/main.meh" >> "$tmp/project/main.meh"
		if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/project/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; printf 'Native global binding control selected LLVM\n' >&2; exit 1; fi
		status=0
		MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || status=$?
		if [ "$status" -ne 0 ] || ! grep -Fq 'global binding passed' "$tmp/run.log" || ! grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log"; then
			cat "$tmp/run.log" >&2; printf '%s/%s returned %s\n' "$backend" "$order" "$status" >&2; exit 1
		fi
		rm "$tmp/test"
	done
done
printf 'Global binding: scalar/imported/bridge scripts, both import orders and 4 native/LLVM executions passed\n'
