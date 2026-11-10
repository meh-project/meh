#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: function_lookup_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-function-lookup.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Function lookup artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/function_lookup" "$tmp/project"
mkdir "$tmp/imports" "$tmp/reject" "$tmp/reject/empty"
cp -R "$tmp/project/hidden" "$tmp/project/visible" "$tmp/reject/"
printf '@mod empty\nfn Other() {}\n' > "$tmp/reject/empty/empty.meh"
for order in binary-first object-first; do
	first=binary; second=object; if [ "$order" = object-first ]; then first=object; second=binary; fi
	printf '@inc %s\n@inc %s\nfn main() {}\n' "$first" "$second" > "$tmp/imports/main.meh"
	if ! "$timeout" -k 2 30 "$compiler" check "$tmp/imports/main.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1; then cat "$tmp/check.log" >&2; exit 1; fi
done
reject()
{
	status=0
	"$timeout" -k 2 30 "$compiler" check "$tmp/reject/main.meh" --stdlib "$stdlib" > "$tmp/reject.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq "$1" "$tmp/reject.log"; then
		cat "$tmp/reject.log" >&2; printf '%s returned %s\n' "$2" "$status" >&2; exit 1
	fi
}
for order in hidden-first visible-first; do
	first=hidden; second=visible; if [ "$order" = visible-first ]; then first=visible; second=hidden; fi
	printf '@inc ./%s\n@inc ./%s\nfn main() { callback = Pick }\n' "$first" "$second" > "$tmp/reject/main.meh"
	reject 'was imported with @inc' "$order hidden reference"
	printf '@inc ./%s\n@inc ./%s\n' "$first" "$second" > "$tmp/reject/main.meh"
	if [ "$first" = hidden ]; then printf 'fn main() { hidden.Pick(1) }\n' >> "$tmp/reject/main.meh"
	else printf 'fn main() { visible.Pick("x") }\n' >> "$tmp/reject/main.meh"; fi
	reject 'argument 1' "$order does not search another signature"
done
printf '@inc ./visible\nfn main() { callback = visible.privatePick }\n' > "$tmp/reject/main.meh"
reject 'lowercase functions are private' 'private function reference'
printf '@inc ./visible\nfn main() { callback = visible.Echo }\n' > "$tmp/reject/main.meh"
reject 'cannot take a reference to the generic function' 'generic function reference'
printf '@inc ./empty\n@inc ./visible\nfn main() { empty.Pick(1) }\n' > "$tmp/reject/main.meh"
reject "unknown function 'empty.Pick'" 'qualified owner has no fallback'
printf '@inc ./visible\nfn main() { visible.Pick[int64](1) }\n' > "$tmp/reject/main.meh"
reject 'does not accept type arguments' 'nongeneric qualified call'
printf '@inc ./visible\nfn main() { visible.Echo[int64, string](1) }\n' > "$tmp/reject/main.meh"
reject 'wrong number of type arguments' 'qualified generic arity'

for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	for order in hidden-first visible-first; do
		printf 'Function lookup execution: %s/%s\n' "$backend" "$order"
		if [ "$order" = hidden-first ]; then printf '@mod function_lookup\n@inc ./hidden\n@inc ./visible\n' > "$tmp/project/main.meh"
		else printf '@mod function_lookup\n@inc ./visible\n@inc ./hidden\n' > "$tmp/project/main.meh"; fi
		sed '1,3d' "$root/tests/toolchain/fixtures/function_lookup/main.meh" >> "$tmp/project/main.meh"
		if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 90 "$compiler" build "$tmp/project/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; printf 'Native function lookup control selected LLVM\n' >&2; exit 1; fi
		status=0
		MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || status=$?
		if [ "$status" -ne 0 ] || ! grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log"; then
			cat "$tmp/run.log" >&2; printf '%s/%s returned %s\n' "$backend" "$order" "$status" >&2; exit 1
		fi
		rm "$tmp/test"
	done
done
printf 'Function lookup: both import orders, 9 visibility/signature rejections and 4 native/LLVM executions passed\n'
