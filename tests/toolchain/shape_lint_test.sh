#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/shape-lint.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fixtures=$root/tests/toolchain/fixtures/shape-lint
cp -R "$fixtures/." "$tmp/"
lint() { "$compiler" shape --lint --stdlib "$stdlib" "$@"; }

lint "$tmp/warnings" 2>"$tmp/findings"
for rule in redundant-copy redundant-has unused-import unused-declaration; do
	grep -Fq "warning: [$rule]" "$tmp/findings"
done
test "$(grep -cF 'warning: [redundant-copy]' "$tmp/findings")" = 2
grep -Fq "No references to imported module 'strings'" "$tmp/findings"
grep -Fq "unused variable 'unusedLocal'" "$tmp/findings"
if lint --check "$tmp/warnings/main.meh" 2>/dev/null; then exit 1; fi
lint --check "$tmp/advisory" 2>"$tmp/findings"
for rule in generic-duplicate match-chain narrow-import; do
	grep -Fq "advisory: [$rule]" "$tmp/findings"
done
lint --check "$tmp/clean" 2>"$tmp/findings"
test ! -s "$tmp/findings"
(cd "$tmp/advisory" && lint --check) 2>"$tmp/findings"
grep -Fq '[generic-duplicate]' "$tmp/findings"
for flag in -p -F -P -d -l -c -r; do
	if lint "$flag" "$tmp/clean" 2>/dev/null; then exit 1; fi
done
mkdir "$tmp/target"
printf 'fn Platform() int64 { ret 1 }\n' >"$tmp/target/platform_darwin_arm64.meh"
printf 'fn Platform() int64 { ret false }\n' >"$tmp/target/platform_windows_x86_64.meh"
lint --check --target darwin/arm64 "$tmp/target"
if lint --target windows/x86_64 "$tmp/target" 2>/dev/null; then exit 1; fi
mkdir -p "$tmp/relative/left/details" "$tmp/relative/right/details" "$tmp/relative/provider"
cat >"$tmp/relative/main.meh" <<'MEH'
@inc ./left
@inc ./right
@inc ./provider
fn main() { println("{}", left.Read() + right.Read() + provider.Read()) }
MEH
for side in left right; do
	cat >"$tmp/relative/$side/read.meh" <<MEH
@mod $side
@inc ./details
fn Read() int64 { ret ${side}details.Read() }
MEH
	printf '@mod %sdetails\nfn Read() int64 { ret 1 }\n' "$side" >"$tmp/relative/$side/details/read.meh"
done
printf '@mod provider\nfn Read() int64 { ret false }\n' >"$tmp/relative/provider/read_freebsd.meh"
printf '@mod provider\nfn Read() int64 { ret 2 }\n' >"$tmp/relative/provider/read_freebsd_x86_64.meh"
lint --check --target freebsd/amd64 "$tmp/relative"

mkdir -p "$tmp/width"
printf '// No host-specific declarations.\n' >"$tmp/width/base.meh"
printf 'fn Width() int64 { ret 32 }\n' >"$tmp/width/provider_wasm32.meh"
printf 'fn Width() int64 { ret 64 }\n' >"$tmp/width/provider_wasm64.meh"
lint --check --target darwin/arm64 "$tmp/width"
for width in 32 64; do
	inventory=$("$compiler" modules --freestanding --target "wasi/wasm$width" "$tmp/width")
	printf '%s\n' "$inventory" | grep -Fq "provider_wasm$width.meh"
	test "$(printf '%s\n' "$inventory" | grep -c 'provider_wasm')" = 1
done

mkdir -p "$tmp/grouped/machine/values"
printf '@mod mehc\n@inc ./machine/values\n' >"$tmp/grouped/sources.meh"
printf '@mod mehc\nfn RootValue() int64 { ret 1 }\n' >"$tmp/grouped/helpers.meh"
printf '@mod mehc\nfn GroupValue() int64 { ret RootValue() }\n' >"$tmp/grouped/machine/values/value.meh"
"$compiler" check --stdlib "$stdlib" "$tmp/grouped/machine/values/../values/value.meh" >"$tmp/grouped/check.log" 2>&1 || {
	cat "$tmp/grouped/check.log" >&2
	exit 1
}

mkdir "$tmp/siblings"
printf '@mod first\nfn Value() int64 { ret 1 }\n' >"$tmp/siblings/main.meh"
for module in second first; do
	printf '@mod %s\nfn Broken(\n' "$module" >"$tmp/siblings/broken.meh"
	if "$compiler" check --stdlib "$stdlib" "$tmp/siblings/main.meh" >"$tmp/siblings.log" 2>&1; then
		test "$module" = second
	else
		test "$module" = first
		grep -Fq 'broken.meh:' "$tmp/siblings.log"
	fi
done

if lint --target invalid "$tmp/clean" 2>/dev/null; then exit 1; fi
if lint "$tmp/missing.meh" 2>/dev/null; then exit 1; fi
printf 'fn Broken() int64 { ret false }\n' >"$tmp/broken.meh"
if lint "$tmp/broken.meh" 2>/dev/null; then exit 1; fi
for group in clean warnings advisory; do diff -r "$fixtures/$group" "$tmp/$group"; done
echo "shape lint: ok"
