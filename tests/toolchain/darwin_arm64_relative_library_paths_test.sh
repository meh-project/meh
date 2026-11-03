#!/bin/bash
set -euo pipefail

compiler=${1:?compiler executable required}
stdlib=${2:?standard library source required}
libraries=${3:?matching shared library directory required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
timeout=$(command -v timeout || command -v gtimeout || true)
[[ -x "$compiler" && -d "$stdlib" && -n "$timeout" ]]
[[ -f "$libraries/libmeh_std.dylib" && -f "$libraries/libmeh_runtime.dylib" ]]
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-relative-library-paths.XXXXXX")
work=$(cd "$work" && pwd -P)
cleanup() {
	local rc=$?
	if [[ "$rc" == 0 ]]; then rm -rf "$work"
	else printf 'relative library path artifacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
mkdir -p "$work/project" "$work/fallback" "$work/beside" "$work/prefix/bin" "$work/prefix/lib" "$work/alone"
for destination in fallback beside prefix/lib; do
	cp "$libraries/libmeh_std.dylib" "$libraries/libmeh_runtime.dylib" "$work/$destination/"
done
shasum -a 256 "$compiler" "$libraries/libmeh_std.dylib" "$libraries/libmeh_runtime.dylib" > "$work/inputs.sha256"
cat > "$work/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/relative-libraries")
	b = p.Binary("hello")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
printf 'fn main() { println("Meh.") }\n' > "$work/project/main.meh"
printf 'Meh.\n' > "$work/expected.stdout"
# The supplied unsuffixed libraries use the auto diagnostic cohort. The static
# control below still exercises the full runtime.
if ! env DYLD_LIBRARY_PATH="$work/fallback" MEH_BACKEND= MEH_CACHE_DIR="$work/cache" \
	"$timeout" -k 5 180 "$compiler" build "$work/project" --stdlib "$stdlib" --opt=balanced --cpu generic \
	--runtime auto --force -o "$work/program" > "$work/build.log" 2>&1; then
	cat "$work/build.log" >&2; exit 1
fi
if grep -Fq 'duplicate -rpath' "$work/build.log"; then
	cat "$work/build.log" >&2; exit 1
fi
otool -L "$work/program" > "$work/dependencies.txt"
otool -l "$work/program" > "$work/load-commands.txt"
cp "$work/program" "$work/beside/program"
cp "$work/program" "$work/prefix/bin/program"
cp "$work/program" "$work/alone/program"
check() {
	local name=$1 program=$2 expected=$3
	env -u DYLD_LIBRARY_PATH -u DYLD_FALLBACK_LIBRARY_PATH -u LD_LIBRARY_PATH \
		-u MEH_LEAK -u MEH_MEMORY_STATS DYLD_PRINT_LIBRARIES=1 \
		"$timeout" -k 5 20 "$program" > "$work/$name.stdout" 2> "$work/$name.trace"
	cmp "$work/expected.stdout" "$work/$name.stdout"
	for library in libmeh_std.dylib libmeh_runtime.dylib; do
		rg "$library" "$work/$name.trace" > "$work/$name.$library.loaded"
		if [[ $(wc -l < "$work/$name.$library.loaded" | tr -d '[:space:]') != 1 ]] || ! rg -Fq "$expected/$library" "$work/$name.$library.loaded"; then
			printf 'error: %s loaded unexpected %s\n' "$name" "$library" >&2
			cat "$work/$name.$library.loaded" >&2; exit 1
		fi
	done
}
check beside "$work/beside/program" "$work/beside"
check prefix "$work/prefix/bin/program" "$work/prefix/lib"
check fallback "$work/alone/program" "$work/fallback"
if ! env MEH_BACKEND= MEH_CACHE_DIR="$work/static-cache" "$timeout" -k 5 180 "$compiler" build \
	"$work/project" --stdlib "$stdlib" --opt=balanced --cpu generic --runtime full --static-runtime --static-stdlib \
	--force -o "$work/static-program" > "$work/static-build.log" 2>&1; then
	cat "$work/static-build.log" >&2; exit 1
fi
otool -L "$work/static-program" > "$work/static-dependencies.txt"
if rg 'libmeh_(std|runtime)\.dylib' "$work/static-dependencies.txt"; then
	printf 'error: static programme depends on a shared Meh library\n' >&2; exit 1
fi
shasum -a 256 -c "$work/inputs.sha256" > "$work/input-check"
if [[ -n ${MEH_TEST_LOG_DIR:-} ]]; then
	[[ ! -e "$MEH_TEST_LOG_DIR" ]]
	mkdir -p "$MEH_TEST_LOG_DIR"
	cp "$work/"*.log "$work/"*.txt "$work/"*.stdout "$work/"*.trace "$work/inputs.sha256" "$work/input-check" "$MEH_TEST_LOG_DIR/"
fi
printf 'relative library paths: sibling, prefix, absolute fallback and static controls passed\n'
