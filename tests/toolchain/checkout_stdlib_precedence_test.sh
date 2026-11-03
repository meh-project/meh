#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-checkout-stdlib.XXXXXX")
trap 'rm -rf "$tmp"' 0 HUP INT TERM
fail() { echo "checkout_stdlib_precedence_test: $*" >&2; exit 1; }
mkdir -p "$tmp/installed/bin" "$tmp/installed/stdlib/runtime" "$tmp/installed/stdlib/os" \
	"$tmp/installed/stdlib/mehk" "$tmp/checkout/mehc" "$tmp/ordinary"
cp "$compiler" "$tmp/installed/bin/mehc"
# The copied bootstrap executable must need no shared Meh library sidecars.
"$tmp/installed/bin/mehc" --version >/dev/null
printf '{"name":"grimdork.net/stdlib/runtime","latest":"dev-dirty"}\n' > "$tmp/installed/stdlib/runtime/manifest.json"
printf 'this deliberately stale build DSL cannot parse\n' > "$tmp/installed/stdlib/mehk/mehk.meh"
printf '@mod os\n' > "$tmp/installed/stdlib/os/os.meh"
cp "$root/mehkfile" "$tmp/checkout/mehkfile"
cp "$root/mehc/mehkfile" "$tmp/checkout/mehc/mehkfile"
cp "$root/mehkfile" "$tmp/ordinary/mehkfile"
ln -s "$root/stdlib" "$tmp/checkout/stdlib"
ln -s "$root/tools" "$tmp/checkout/tools"
ln -s "$root/docs" "$tmp/checkout/docs"
cp "$root/README.md" "$tmp/checkout/README.md"
export MEH_CACHE_DIR="$tmp/cache" MEH_MODULE_CACHE="$tmp/modules" MEHK_TEST_GRAPH_ONLY=1
if ! "$tmp/installed/bin/mehc" build "$tmp/checkout" > "$tmp/output" 2>&1; then
	cat "$tmp/output" >&2
	fail 'checkout stdlib was not selected before evaluating the build file'
fi
if "$tmp/installed/bin/mehc" build "$tmp/ordinary" > "$tmp/output" 2>&1; then
	fail 'stale installed stdlib fixture unexpectedly worked'
fi
if "$tmp/installed/bin/mehc" build "$tmp/checkout" --stdlib "$tmp/installed/stdlib" > "$tmp/output" 2>&1; then
	fail 'explicit stdlib override was ignored'
fi
if [ "$(uname -s):$(uname -m)" = Darwin:arm64 ]; then
	# Explicit internal linking skips validation of unused Apple linker tools.
	# Checkout and ordinary projects share the normal external-linker default.
	mkdir -p "$tmp/developer/Toolchains/XcodeDefault.xctoolchain"
	for project in "$tmp/checkout" "$tmp/checkout/mehc/"; do
		if ! DEVELOPER_DIR="$tmp/developer" TOOLCHAINS=default SDKROOT= MEH_BACKEND= \
			"$tmp/installed/bin/mehc" build "$project" --linker mld > "$tmp/output" 2>&1; then
			cat "$tmp/output" >&2
			fail 'compiler checkout validated an unused external linker'
		fi
	done
	if ! (cd "$tmp/checkout/mehc" && DEVELOPER_DIR="$tmp/developer" TOOLCHAINS=default SDKROOT= MEH_BACKEND= \
		"$tmp/installed/bin/mehc" build --linker mld) > "$tmp/output" 2>&1; then
		cat "$tmp/output" >&2
		fail 'implicit current-directory build lost compiler checkout defaults'
	fi
	if DEVELOPER_DIR="$tmp/developer" TOOLCHAINS=default SDKROOT= MEH_BACKEND= \
		"$tmp/installed/bin/mehc" build "$tmp/checkout/mehc" --linker "$tmp/missing-linker" > "$tmp/output" 2>&1; then
		fail 'compiler checkout ignored an explicit missing linker'
	fi
	grep -Fq "$tmp/missing-linker" "$tmp/output" || { cat "$tmp/output" >&2; fail 'selected linker diagnostic missing'; }
	for project in "$tmp/ordinary" "$tmp/checkout/mehc"; do
		if DEVELOPER_DIR="$tmp/developer" TOOLCHAINS=default SDKROOT= MEH_BACKEND= \
			"$tmp/installed/bin/mehc" build "$project" --stdlib "$root/stdlib" > "$tmp/output" 2>&1; then
			fail 'default build did not require the selected Apple linker'
		fi
		grep -Fq 'utility not found in selected developer tools: ld' "$tmp/output" || { cat "$tmp/output" >&2; fail 'default linker diagnostic missing'; }
	done
fi
echo 'checkout_stdlib_precedence_test: ok'
