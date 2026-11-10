#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: value_dot_imports_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-value-dot-imports.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Qualified value artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/value_namespaces" "$tmp/project"
mkdir "$tmp/project/hidden" "$tmp/project/empty"
printf '@mod hidden\nmut Value:int64 = 99\n' > "$tmp/project/hidden/hidden.meh"
printf '@mod empty\nconst Other:int64 = 1\n' > "$tmp/project/empty/empty.meh"
reject()
{
	status=0
	"$timeout" -k 2 30 "$compiler" check "$tmp/project/main.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq "$1" "$tmp/check.log"; then
		cat "$tmp/check.log" >&2; printf '%s returned %s\n' "$2" "$status" >&2; exit 1
	fi
}
for order in left-first right-first; do
	first=left; second=right; if [ "$order" = right-first ]; then first=right; second=left; fi
	printf '@mod value_namespaces\n@inc ./%s\n@inc ./%s\nfn main() { right.RejectAssignment() }\n' "$first" "$second" > "$tmp/project/main.meh"
	printf '\nfn RejectAssignment() { Value = 99 }\n' >> "$tmp/project/right/right.meh"
	reject 'it is a module constant' "$order owning constant write"
	cp "$root/tests/toolchain/fixtures/value_namespaces/right/right.meh" "$tmp/project/right/right.meh"
	printf '@mod value_namespaces\n@inc ./%s\n@inc ./%s\nfn main() { right.Value = 99 }\n' "$first" "$second" > "$tmp/project/main.meh"
	reject 'cannot assign to constant' "$order qualified constant write"
done
# A qualified member must never fall back to an unrelated qualified import.
printf '@mod value_namespaces\n@inc ./empty\n@inc ./right\nfn main() int64 { ret empty.Value }\n' > "$tmp/project/main.meh"
reject 'error: cannot access member of non-struct type invalid type' 'unrelated qualified member'
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	for order in left-first right-first; do
		for kind in constant global; do
			printf '@mod value_namespaces\n@inc ./hidden\n' > "$tmp/project/main.meh"
			left=inc; right=inc; expected=22; owner=right
			if [ "$kind" = global ]; then left=inc; right=inc; expected=11; owner=left; fi
			if [ "$order" = left-first ]; then
				printf '@%s ./left\n@%s ./right\n' "$left" "$right" >> "$tmp/project/main.meh"
			else printf '@%s ./right\n@%s ./left\n' "$right" "$left" >> "$tmp/project/main.meh"; fi
			cat >> "$tmp/project/main.meh" <<EOF
fn main() int64
{
	if $owner.Value != $expected { ret 1 }
	if left.Value != 11 or left.Get() != 11 { ret 2 }
	if right.Value != 22 or right.Get() != 22 or right.GetNext(99) != 23 { ret 3 }
	ret 0
}
EOF
			if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 90 "$compiler" build "$tmp/project/main.meh" \
				--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 \
				--force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
			status=0
			"$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || status=$?
			if [ "$status" -ne 0 ]; then cat "$tmp/run.log" >&2; printf '%s/%s/%s returned %s\n' "$backend" "$order" "$kind" "$status" >&2; exit 1; fi
			rm "$tmp/test"
		done
	done
done
printf 'Qualified value imports: 8 native/LLVM executions and 5 assignment/member rejections passed\n'
