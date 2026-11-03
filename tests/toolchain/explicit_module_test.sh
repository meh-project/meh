#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: explicit_module_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-explicit-modules.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Explicit module artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixture="$root/tests/toolchain/fixtures/directory_modules"
export MEH_CACHE_DIR="$tmp/cache"
source_file()
{
	: > "$1"
	if [ "$2" != implicit ]; then printf '@mod %s\n' "$2" >> "$1"; fi
	cat "$fixture/$3.meh" >> "$1"
}
project()
{
	mkdir "$1"
	source_file "$1/a_helper.meh" "$2" helper
	source_file "$1/z_main.meh" "$3" main
}
reject()
{
	expected=$1; shift
	status=0
	"$timeout" -k 2 30 "$compiler" check "$@" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq "$expected" "$tmp/check.log"; then cat "$tmp/check.log" >&2; printf 'Explicit check rejection returned %s\n' "$status" >&2; exit 1; fi
	printf 'preserved output\n' > "$tmp/output"
	cp "$tmp/output" "$tmp/expected-output"
	status=0
	MEH_BACKEND="$selection" "$timeout" -k 2 30 "$compiler" build "$@" --stdlib "$stdlib" --static-runtime --static-stdlib --workers 2 --force -o "$tmp/output" > "$tmp/build.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq "$expected" "$tmp/build.log" || ! cmp -s "$tmp/output" "$tmp/expected-output"; then cat "$tmp/build.log" >&2; printf 'Explicit build rejection returned %s\n' "$status" >&2; exit 1; fi
	rm "$tmp/output"
}
execute()
{
	if ! "$timeout" -k 2 30 "$compiler" check "$@" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || ! grep -Fq "check: $1 ok" "$tmp/check.log"; then cat "$tmp/check.log" >&2; exit 1; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$@" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! grep -Fq "BUILD $1 ->" "$tmp/build.log" || { [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; }; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || ! grep -Fxq 'directory module passed' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
}
for modules in 'audit implicit' 'implicit audit' 'alpha beta'; do
	set -- $modules
	project "$tmp/reject-$1-$2" "$1" "$2"
done
for scheme in unmarked main mixed explicit; do
	case "$scheme" in unmarked) helper_module=implicit; main_module=implicit ;; main) helper_module=main; main_module=main ;; mixed) helper_module=main; main_module=implicit ;; explicit) helper_module=audit; main_module=audit ;; esac
	project "$tmp/valid-$scheme" "$helper_module" "$main_module"
done
source_file "$tmp/valid-explicit/unselected.meh" audit parse_error
mkdir "$tmp/failures" "$tmp/directory"
source_file "$tmp/failures/valid.meh" main main
cp "$fixture/parse_error.meh" "$tmp/failures/parse.meh"
ln -s "$tmp/failures/absent" "$tmp/failures/read.meh"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	for modules in 'audit implicit' 'implicit audit' 'alpha beta'; do
		set -- $modules
		first_module=$1; second_module=$2
		if [ "$first_module" = implicit ]; then first_module=main; fi
		if [ "$second_module" = implicit ]; then second_module=main; fi
		directory="$tmp/reject-$1-$2"
		reject "z_main.meh: file declares @mod '$second_module' but the module directory expects '$first_module'" "$directory/a_helper.meh" "$directory/z_main.meh"
		reject "a_helper.meh: file declares @mod '$first_module' but the module directory expects '$second_module'" "$directory/z_main.meh" "$directory/a_helper.meh"
	done
	for invalid in directory parse read; do
		case "$invalid" in directory) path="$tmp/directory/"; expected='accept files, not directory' ;; parse) path="$tmp/failures/parse.meh"; expected='error parsing' ;; read) path="$tmp/failures/read.meh"; expected='error: errno 2' ;; esac
		reject "$expected" "$tmp/failures/valid.meh" "$path"
		reject "$expected" "$path" "$tmp/failures/valid.meh"
	done
	reject "duplicate function 'helper'" "$tmp/valid-unmarked/a_helper.meh" "$tmp/valid-unmarked/a_helper.meh"
	for scheme in unmarked main mixed explicit; do
		execute "$tmp/valid-$scheme/a_helper.meh" "$tmp/valid-$scheme/z_main.meh"
		execute "$tmp/valid-$scheme/z_main.meh" "$tmp/valid-$scheme/a_helper.meh"
	done
	foreign="$tmp/foreign-$backend"
	printf 'foreign output\n' > "$foreign"
	cp "$foreign" "$tmp/expected-foreign"
	status=0
	MEH_BACKEND="$selection" "$timeout" -k 2 30 "$compiler" build "$tmp/valid-unmarked/a_helper.meh" "$tmp/valid-unmarked/z_main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 -o "$foreign" > "$tmp/foreign.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq 'already exists (use --force to overwrite)' "$tmp/foreign.log" || ! cmp -s "$foreign" "$tmp/expected-foreign"; then cat "$tmp/foreign.log" >&2; printf 'Foreign output guard returned %s\n' "$status" >&2; exit 1; fi
	printf 'Explicit module %s: 6 module rejections, 6 operand failures, duplicate/foreign-output rejections and 8 executions passed\n' "$backend"
done
