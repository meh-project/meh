#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'darwin_arm64_strip_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_arm64_strip_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_strip_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-strip.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
fail() { echo "darwin_arm64_strip_test: $*" >&2; exit 1; }
nm=$(sh "$root/scripts/llvm-tool.sh" llvm-nm)
apple_strip=$(/usr/bin/xcrun --find strip)
apple_dsymutil=$(/usr/bin/xcrun --find dsymutil)
if ! "$compiler" script-lib --help >/dev/null 2>&1; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmp/bootstrap-cache" \
		"$compiler" build "$root/mehc" --stdlib "$stdlib" --force -o "$tmp/mehc" > "$tmp/bootstrap.log" 2>&1 || {
		cat "$tmp/bootstrap.log" >&2; fail 'could not bootstrap stage2'
	}
	compiler="$tmp/mehc"
fi
cat > "$tmp/main.meh" <<'EOF'
fn stripProbe(value:int64) int64 { ret value + 1 }
fn main() { _ = stripProbe(6) }
EOF
check()
{
	label=$1; backend=$2; stripped=$3; shift 3
	output="$tmp/$label"
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" \
		"$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --force \
		-o "$output" --verbose "$@" > "$tmp/$label.log" 2>&1; then
		cat "$tmp/$label.log" >&2; fail "$label build failed"
	fi
	"$output" || fail "$label executable failed"
	case "$label" in internal-*)
		/usr/bin/codesign --verify --strict "$output" || fail "$label signature failed"
		/usr/bin/dyld_info -validate_only "$output" || fail "$label dyld validation failed"
		;;
	esac
	if [ -z "$backend" ] && [ "$stripped" = yes ]; then
		grep -Fq "$apple_strip" "$tmp/$label.log" || fail "$label did not select Apple strip"
	fi
	if [ "$label" = debug ]; then
		grep -Fq "$apple_dsymutil" "$tmp/$label.log" || fail 'debug build did not select Apple dsymutil'
	fi
	"$nm" --defined-only "$output" > "$tmp/symbols"
	if grep -Eq '[[:space:]]_main$' "$tmp/symbols"; then actual=no; else actual=yes; fi
	if [ "$actual" != "$stripped" ]; then
		cat "$tmp/symbols" >&2; fail "$label stripping policy mismatch"
	fi
}
check default '' yes
check speed '' yes --opt=speed
check size '' yes --opt=size
check aggressive '' yes --opt=aggressive
check never '' no --strip=never
check debug '' no --debug-info
[ -d "$tmp/debug.dSYM" ] || fail 'debug build produced no dSYM'
check profiling '' no --profile-symbols
check sanitizer '' no --sanitize=address
check always '' yes --profile-symbols --strip=always
check internal-default '' yes --linker=mld
check internal-never '' no --linker=mld --strip=never
check internal-profiling '' no --linker=mld --profile-symbols
check internal-always '' yes --linker=mld --profile-symbols --strip=always
check llvm-default llvm yes
check llvm-never llvm no --strip=never
# Check default settings again after exercising the other policies.
check default '' yes
echo 'darwin_arm64_strip_test: default stripping, symbol retention, overrides and execution pass'
