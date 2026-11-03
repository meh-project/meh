#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: value_namespaces_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-value-namespaces.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Value namespace artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/value_namespaces" "$tmp/project"
mkdir "$tmp/duplicates" "$tmp/policy"
for first in const mut; do
	for second in const mut; do
		for layout in same sibling; do
			printf '@mod duplicates\n%s Value:int64 = 11\n' "$first" > "$tmp/duplicates/main.meh"
			if [ "$layout" = same ]; then
				rm -f "$tmp/duplicates/other.meh"
				printf '%s Value:int64 = 22\n' "$second" >> "$tmp/duplicates/main.meh"
			else printf '@mod duplicates\n%s Value:int64 = 22\n' "$second" > "$tmp/duplicates/other.meh"; fi
			printf 'fn main() {}\n' >> "$tmp/duplicates/main.meh"
			status=0
			"$timeout" -k 2 30 "$compiler" check "$tmp/duplicates/main.meh" --stdlib "$stdlib" > "$tmp/reject.log" 2>&1 || status=$?
			if [ "$status" -ne 1 ] || ! grep -Fq "duplicate value 'Value' in module 'duplicates'" "$tmp/reject.log"; then
				cat "$tmp/reject.log" >&2; printf 'Duplicate %s/%s (%s) returned %s\n' "$first" "$second" "$layout" "$status" >&2; exit 1
			fi
		done
	done
done
build_run()
{
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 90 "$compiler" build "$1" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 \
		--force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	status=0
	"$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || status=$?
	if [ "$status" -ne 0 ]; then cat "$tmp/run.log" >&2; printf '%s returned %s\n' "$1" "$status" >&2; exit 1; fi
	rm "$tmp/test"
}
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	for order in left-first right-first; do
		first=left; second=right; if [ "$order" = right-first ]; then first=right; second=left; fi
		printf '@mod value_namespaces\n@inc ./%s\n@inc ./%s\n' "$first" "$second" > "$tmp/project/main.meh"
		sed '1,3d' "$root/tests/toolchain/fixtures/value_namespaces/main.meh" >> "$tmp/project/main.meh"
		build_run "$tmp/project/main.meh"
	done
	for kind in const mut; do
		cat > "$tmp/policy/main.meh" <<EOF
@mod policy_shadow
@inc runtime
$kind runtimeDiagnosticsEnabled:int64 = 17
$kind coroFixedWorkerTotal:int64 = 23
$kind programDone:uint64 = 31
fn diagnostics() int64 { ret runtimeDiagnosticsEnabled }
fn workers() int64 { ret coroFixedWorkerTotal }
fn done() uint64 { ret programDone }
fn main() int64
{
	if diagnostics() != 17 or workers() != 23 or done() != uint64(31) { ret 1 }
	if runtime.WorkerCount() != 2 { ret 2 }
EOF
		if [ "$kind" = mut ]; then
			cat >> "$tmp/policy/main.meh" <<'EOF'
	runtimeDiagnosticsEnabled = 41; coroFixedWorkerTotal = 43; programDone = uint64(47)
	if diagnostics() != 41 or workers() != 43 or done() != uint64(47) { ret 3 }
EOF
		fi
		printf '\tret 0\n}\n' >> "$tmp/policy/main.meh"
		build_run "$tmp/policy/main.meh"
	done
done
printf 'Value namespaces: duplicates, both import orders, getters, mutation and runtime policy shadows passed\n'
