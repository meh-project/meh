#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: directory_module_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-directory-modules.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Directory module artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixture="$root/tests/toolchain/fixtures/directory_modules"
export MEH_CACHE_DIR="$tmp/cache"
source_file()
{
	output=$1; module=$2; template=$3
	: > "$output"
	if [ "$module" != implicit ]; then printf '@mod %s\n' "$module" >> "$output"; fi
	cat "$fixture/$template.meh" >> "$output"
}
project()
{
	directory=$1; helper_module=$2; main_module=$3; order=$4
	mkdir "$directory"
	helper_file=a; main_file=z
	if [ "$order" = main-first ]; then helper_file=z; main_file=a; fi
	source_file "$directory/$helper_file.meh" "$helper_module" helper
	source_file "$directory/$main_file.meh" "$main_module" main
}
reject()
{
	directory=$1; expected=$2
	printf 'preserved output\n' > "$tmp/output"
	cp "$tmp/output" "$tmp/expected-output"
	status=0
	MEH_BACKEND="$selection" "$timeout" -k 2 30 "$compiler" build "$directory" --stdlib "$stdlib" --static-runtime --static-stdlib --workers 2 --force -o "$tmp/output" > "$tmp/build.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq "$expected" "$tmp/build.log" || ! cmp -s "$tmp/output" "$tmp/expected-output"; then cat "$tmp/build.log" >&2; printf 'Directory rejection failed: %s/%s status %s\n' "$backend" "$directory" "$status" >&2; exit 1; fi
	rm "$tmp/output"
}
execute()
{
	directory=$1
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$directory" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || ! grep -Fxq 'directory module passed' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
}
for modules in 'audit implicit' 'implicit audit' 'alpha beta'; do
	set -- $modules
	for order in helper-first main-first; do project "$tmp/reject-$1-$2-$order" "$1" "$2" "$order"; done
done
for scheme in unmarked main mixed explicit; do
	case "$scheme" in unmarked) helper_module=implicit; main_module=implicit ;; main) helper_module=main; main_module=main ;; mixed) helper_module=main; main_module=implicit ;; explicit) helper_module=audit; main_module=audit ;; esac
	project "$tmp/valid-$scheme" "$helper_module" "$main_module" helper-first
done
mkdir "$tmp/parse" "$tmp/read" "$tmp/empty" "$tmp/platform"
cp "$fixture/parse_error.meh" "$tmp/parse/a.meh"
ln -s "$tmp/read/absent" "$tmp/read/a.meh"
case "$(uname -s)" in Darwin) host_os=darwin; other_os=linux ;; Linux) host_os=linux; other_os=darwin ;; *) echo 'Unsupported host for directory variant control' >&2; exit 1 ;; esac
case "$(uname -m)" in arm64|aarch64) host_arch=arm64 ;; x86_64) host_arch=x86_64 ;; *) echo 'Unsupported host architecture' >&2; exit 1 ;; esac
source_file "$tmp/platform/main.meh" main main
source_file "$tmp/platform/helper_${host_os}_${host_arch}.meh" main helper
cp "$fixture/parse_error.meh" "$tmp/platform/helper_${host_os}.meh"
cp "$fixture/parse_error.meh" "$tmp/platform/ignored_${other_os}_${host_arch}.meh"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	for modules in 'audit implicit' 'implicit audit' 'alpha beta'; do
		set -- $modules
		for order in helper-first main-first; do
			first=$1; second=$2
			if [ "$order" = main-first ]; then first=$2; second=$1; fi
			if [ "$first" = implicit ]; then first=main; fi
			if [ "$second" = implicit ]; then second=main; fi
			directory="$tmp/reject-$1-$2-$order"
			expected="z.meh: file declares @mod '$second' but the module directory expects '$first'"
			status=0
			"$timeout" -k 2 30 "$compiler" check "$directory" --stdlib "$stdlib" > "$tmp/check.log" 2>&1 || status=$?
			if [ "$status" -ne 1 ] || ! grep -Fq "$expected" "$tmp/check.log"; then cat "$tmp/check.log" >&2; printf 'Directory check rejection returned %s\n' "$status" >&2; exit 1; fi
			reject "$directory" "$expected"
		done
	done
	reject "$tmp/parse" 'error parsing'
	reject "$tmp/read" 'error: errno 2'
	if ! grep -Fq 'error:' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	reject "$tmp/empty" 'no Meh sources found'
	for scheme in unmarked main mixed explicit; do execute "$tmp/valid-$scheme"; done
	execute "$tmp/platform"
	printf 'Directory module %s: 6 module rejections, parse/read/empty failures and 5 executions passed\n' "$backend"
done
