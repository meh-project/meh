#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: parser_file_boundary_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-parser-boundary.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "parser boundary artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] && [ -x "$compiler" ] || exit 1
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
reject()
{
	mode=$1; source=$2; message=${3:-"unexpected '}' at top level"}
	status=0
	set -- "$compiler" "$mode"
	if [ "$mode" != dump-ast ]; then set -- "$@" --stdlib "$stdlib"; fi
	set -- "$@" "$source"
	"$timeout" -k 2 30 "$@" > "$tmp/output" 2> "$tmp/error" || status=$?
	[ "$status" -eq 1 ] && grep -Fq "$message" "$tmp/error" || {
		cat "$tmp/output" "$tmp/error" >&2; echo "unexpected $mode status: $status" >&2; exit 1
	}
}
for mode in check dump-ast script; do
	reject "$mode" "$root/tests/reject/invalid_unmatched_closing_brace.meh"
	reject "$mode" "$root/tests/reject/invalid_zero_alignment.meh" '@align requires a positive power of two'
	reject "$mode" "$root/tests/reject/invalid_orphan_directive.meh" 'declaration directive has no target'
done
mkdir -p "$tmp/project/broken" "$tmp/unit"
printf '@mod broken\nconst Value:int64 = 7\n}\n' > "$tmp/project/broken/value.meh"
printf '@inc ./broken\nfn main() { println(broken.Value) }\n' > "$tmp/project/main.meh"
reject check "$tmp/project/main.meh"
grep -Fq 'value.meh:3:1' "$tmp/error"
for fixture in invalid_zero_alignment invalid_orphan_directive; do
	printf '@mod broken\nconst Value:int64 = 7\n' > "$tmp/project/broken/value.meh"
	cat "$root/tests/reject/$fixture.meh" >> "$tmp/project/broken/value.meh"
	message='declaration directive has no target'
	if [ "$fixture" = invalid_zero_alignment ]; then message='@align requires a positive power of two'; fi
	reject check "$tmp/project/main.meh" "$message"
done
# Removed imports fail before resolution, even when unused or nonexistent.
printf '@mod broken\nfn imported( {\n' > "$tmp/project/broken/value.meh"
for path in broken ./broken missing ./missing; do
	for layout in direct transitive; do
		printf '@dot %s\nfn main() {}\n' "$path" > "$tmp/project/main.meh"
		if [ "$layout" = transitive ]; then
			mkdir -p "$tmp/project/bridge"
			cp "$tmp/project/main.meh" "$tmp/project/bridge/bridge.meh"
			printf '@inc ./bridge\nfn main() {}\n' > "$tmp/project/main.meh"
		fi
		for mode in check dump-ast script build; do
			# dump-ast intentionally parses only the primary file.
			if [ "$layout" = transitive ] && [ "$mode" = dump-ast ]; then continue; fi
			printf 'existing output\n' > "$tmp/sentinel"
			cp "$tmp/sentinel" "$tmp/result"
			status=0
			set -- "$compiler" "$mode" "$tmp/project/main.meh"
			if [ "$mode" != dump-ast ]; then set -- "$@" --stdlib "$stdlib"; fi
			if [ "$mode" = build ]; then set -- "$@" --force -o "$tmp/result"; fi
			"$timeout" -k 2 30 "$@" > "$tmp/output" 2> "$tmp/error" || status=$?
			[ "$status" = 1 ] && grep -Fq '@dot has been removed; use @inc and qualify imported names.' "$tmp/error" || {
				cat "$tmp/output" "$tmp/error" >&2; exit 1
			}
			if grep -Eq 'could not find|expected parameter|unsafe @inc' "$tmp/error"; then cat "$tmp/error" >&2; exit 1; fi
			cmp "$tmp/sentinel" "$tmp/result"
		done
	done
done
# Recovery stops at the directive line and still diagnoses the following line.
printf '@dot ./missing\n}\n' > "$tmp/recovery.meh"
reject check "$tmp/recovery.meh" '@dot has been removed'
grep -Fq "unexpected '}' at top level" "$tmp/error"
cp "$root/tests/syntax/shape.meh" "$tmp/unit/shape.meh"
cat > "$tmp/unit/main.meh" <<'EOF'
@inc test
fn main() int64
{
	t = new test.Tester
	testShape(t)
	ret t.summary("syntax shape")
}
EOF
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=--linker=/usr/bin/ld; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
	MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/$backend" > "$tmp/$backend.out" 2> "$tmp/$backend.err" || {
		cat "$tmp/$backend.out" "$tmp/$backend.err" >&2; exit 1
	}
	cmp "$tmp/leaks" "$tmp/$backend.err"
	rm "$tmp/$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
echo 'parser boundaries: root/import/CLI rejection and native/LLVM shape controls pass with zero leaks'
