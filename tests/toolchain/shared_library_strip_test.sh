#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}; receipts=${3:-}
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-shared-strip.XXXXXX")
cache=${MEH_CACHE_DIR:-"$tmp/cache"}
cleanup() {
	status=$?
	if [ -n "$receipts" ]; then mkdir -p "$receipts"; for file in "$tmp"/*.log "$tmp"/*.sha256 "$tmp"/*.symbols "$tmp"/*.uuid "$tmp"/*.header; do [ ! -f "$file" ] || cp "$file" "$receipts/"; done; fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Shared strip artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source" "$tmp/active" "$tmp/consumer" "$tmp/poison" "$tmp/poison/bin"
cat > "$tmp/source/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("local/shared-strip")
	l = p.SharedLibrary("stripprobe")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
cat > "$tmp/source/exports.meh" <<'MEH'
@mod stripprobe
fn helper(value:int64) int64 { ret value + 17 }
fn Value(value:int64) int64 { ret helper(value) }
MEH
cat > "$tmp/consumer.c" <<'C'
#include "stripprobe.h"
int main(void) { return stripprobe_value(6) == 23 ? 0 : 1; }
C
cat > "$tmp/consumer/main.meh" <<'MEH'
@dynlib "../active/libstripprobe.dylib"
extern fn Value(value:int64) int64
fn main() int64
{
	if Value(6) == 23 { ret 0 }
	ret 1
}
MEH
cat > "$tmp/poison/bin/llvm-strip" <<'SH'
#!/bin/sh
if [ "$1" = --version ]; then printf 'LLVM version 23.1.3\n'; exit 0; fi
printf 'selected shared strip failure\n' >&2
exit 23
SH
chmod +x "$tmp/poison/bin/llvm-strip"
find "$tmp/source" "$tmp/consumer" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" "$tmp/consumer.c" "$tmp/poison/bin/llvm-strip" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
nm=$(sh "$root/scripts/llvm-tool.sh" llvm-nm)
dwarfdump=$(/usr/bin/xcrun --find dwarfdump)
unset MEH_LEAK MEH_LLVM_PREFIX
: > "$tmp/produced.sha256"
for backend in ${MEH_SHARED_STRIP_BACKENDS:-native llvm}; do
	selection=; linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=/usr/bin/ld; fi
	for policy in auto never always debug-always; do
		label="$backend-$policy"; mkdir "$tmp/$label"
		output="$tmp/$label/libstripprobe.dylib"
		set -- --strip "$policy"
		if [ "$policy" = always ]; then set -- --strip always --profile-symbols; fi
		if [ "$policy" = debug-always ]; then set -- --strip always --debug-info; fi
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 120 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$linker" --opt debug --force --verbose -o "$output" "$@" > "$tmp/$label.log" 2>&1 || { cat "$tmp/$label.log" >&2; exit 1; }
		/usr/bin/codesign --verify --strict "$output" > "$tmp/$label.signature.log" 2>&1 || { cat "$tmp/$label.signature.log" >&2; exit 1; }
		"$nm" --defined-only "$output" > "$tmp/$label.symbols" 2> "$tmp/$label.nm.log"
		case "$policy" in
			auto|never) grep -Fq '_stripprobe.Value' "$tmp/$label.symbols" ;;
			*) if grep -Fq '_stripprobe.Value' "$tmp/$label.symbols"; then printf '%s retained native symbols despite explicit stripping\n' "$label" >&2; exit 1; fi ;;
		esac
		if [ "$policy" = auto ]; then cp "$tmp/$label/stripprobe.h" "$tmp/$backend.header"; else cmp "$tmp/$backend.header" "$tmp/$label/stripprobe.h"; fi
		shasum -a 256 "$output" "$tmp/$label/stripprobe.h" >> "$tmp/produced.sha256"
		if [ "$policy" = debug-always ]; then
			bundle="$output.dSYM"
			[ -f "$bundle/Contents/Resources/DWARF/libstripprobe.dylib" ]
			"$dwarfdump" --verify "$bundle" > "$tmp/$label.dwarf.log" 2>&1
			"$dwarfdump" --uuid "$output" > "$tmp/$label.image.uuid"
			"$dwarfdump" --uuid "$bundle" > "$tmp/$label.debug.uuid"
			[ "$(awk '{print $2}' "$tmp/$label.image.uuid")" = "$(awk '{print $2}' "$tmp/$label.debug.uuid")" ]
			"$dwarfdump" --debug-line "$bundle" > "$tmp/$label.lines.log"
			grep -Fq 'exports.meh' "$tmp/$label.lines.log"
		fi
		cp "$output" "$tmp/active/replacement"; mv "$tmp/active/replacement" "$tmp/active/libstripprobe.dylib"
		if [ ! -f "$tmp/consumer-c" ] || [ "$policy" = always ]; then
			/usr/bin/clang -I "$tmp/$label" "$tmp/consumer.c" "$tmp/active/libstripprobe.dylib" -Wl,-rpath,"$tmp/active" -o "$tmp/consumer-c" > "$tmp/$label.c-consumer-build.log" 2>&1 || { cat "$tmp/$label.c-consumer-build.log" >&2; exit 1; }
			MEH_BACKEND= MEH_CACHE_DIR="$cache" "$limit" -k 5 120 "$compiler" build "$tmp/consumer" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker mld --strip never --force -o "$tmp/consumer-meh" > "$tmp/$label.meh-consumer-build.log" 2>&1 || { cat "$tmp/$label.meh-consumer-build.log" >&2; exit 1; }
		fi
		"$limit" -k 2 15 "$tmp/consumer-c" > "$tmp/$label.c.log" 2>&1 || { cat "$tmp/$label.c.log" >&2; exit 1; }
		"$limit" -k 2 15 "$tmp/consumer-meh" > "$tmp/$label.meh.log" 2>&1 || { cat "$tmp/$label.meh.log" >&2; exit 1; }
	done
	diff -u "$tmp/$backend-auto.symbols" "$tmp/$backend-never.symbols" > "$tmp/$backend-retention.log"
	printf 'Shared strip: %s auto/never/always/debug, signatures and C/Meh exports passed\n' "$backend"
done
if [ -d "$tmp/llvm-debug-always" ]; then
	output="$tmp/llvm-debug-always/libstripprobe.dylib"
	find "$tmp/llvm-debug-always" -type f -exec shasum -a 256 {} + > "$tmp/published.sha256"
	if MEH_BACKEND=llvm MEH_LLVM_PREFIX="$tmp/poison" MEH_CACHE_DIR="$cache" "$limit" -k 5 120 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker /usr/bin/ld --opt debug --strip always --debug-info --force -o "$output" > "$tmp/strip-failure.log" 2>&1; then printf 'selected strip failure was ignored\n' >&2; exit 1; fi
	grep -Fq 'selected shared strip failure' "$tmp/strip-failure.log"
	shasum -a 256 -c "$tmp/published.sha256" > "$tmp/published.verify.log"
fi
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
