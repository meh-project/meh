#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mehk_directory_module_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-mehk-directory.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mehk directory artefacts: %s\n' "$tmp" >&2; fi; }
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
	mkdir -p "$1/src"
	cat > "$1/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/audit/directory-target")
	b = p.Binary("probe")
	b.Source("src")
	mehk.AddProject(p)
}
EOF
}
reject()
{
	directory=$1; expected=$2
	printf 'preserved output\n' > "$tmp/output"
	cp "$tmp/output" "$tmp/expected-output"
	status=0
	MEH_BACKEND="$selection" "$timeout" -k 2 30 "$compiler" build "$directory" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/output" > "$tmp/build.log" 2>&1 || status=$?
	if [ "$status" -ne 1 ] || ! grep -Fq "$expected" "$tmp/build.log" || ! cmp -s "$tmp/output" "$tmp/expected-output"; then cat "$tmp/build.log" >&2; printf 'Mehk directory rejection returned %s\n' "$status" >&2; exit 1; fi
	rm "$tmp/output"
}
execute()
{
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$1" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || ! grep -Fxq 'directory module passed' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
}
for order in helper-first main-first; do
	project "$tmp/mixed-$order"
	helper=a; main=z
	if [ "$order" = main-first ]; then helper=z; main=a; fi
	source_file "$tmp/mixed-$order/src/$helper.meh" audit helper
	source_file "$tmp/mixed-$order/src/$main.meh" implicit main
done
for kind in parse read empty unmarked named platform; do project "$tmp/$kind"; done
cp "$fixture/parse_error.meh" "$tmp/parse/src/a.meh"
ln -s "$tmp/read/src/absent" "$tmp/read/src/a.meh"
for kind in unmarked named; do
	module=implicit; if [ "$kind" = named ]; then module=audit; fi
	source_file "$tmp/$kind/src/a.meh" "$module" helper
	source_file "$tmp/$kind/src/z.meh" "$module" main
done
printf 'this nested mehkfile must not be parsed\n' > "$tmp/named/src/mehkfile"
case "$(uname -s)" in Darwin) host_os=darwin; other_os=linux ;; Linux) host_os=linux; other_os=darwin ;; *) echo 'Unsupported host for mehk variant control' >&2; exit 1 ;; esac
case "$(uname -m)" in arm64|aarch64) host_arch=arm64 ;; x86_64) host_arch=x86_64 ;; *) echo 'Unsupported host architecture' >&2; exit 1 ;; esac
source_file "$tmp/platform/src/main.meh" implicit main
source_file "$tmp/platform/src/helper_${host_os}_${host_arch}.meh" implicit helper
cp "$fixture/parse_error.meh" "$tmp/platform/src/helper_${host_os}.meh"
cp "$fixture/parse_error.meh" "$tmp/platform/src/ignored_${other_os}_${host_arch}.meh"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	reject "$tmp/mixed-helper-first" "z.meh: file declares @mod 'main' but the module directory expects 'audit'"
	reject "$tmp/mixed-main-first" "z.meh: file declares @mod 'audit' but the module directory expects 'main'"
	reject "$tmp/parse" 'error parsing'
	reject "$tmp/read" 'error: errno 2'
	reject "$tmp/empty" 'no Meh sources found'
	for kind in unmarked named platform; do execute "$tmp/$kind"; done
	printf 'Mehk directory %s: 5 rejections and 3 executions passed\n' "$backend"
done
