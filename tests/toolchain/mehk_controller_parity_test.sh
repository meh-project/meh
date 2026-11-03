#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-controller-parity.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "mehk_controller_parity_test: $*" >&2
	exit 1
}

meh=${MEH_COMPILER:-}
if [ -z "$meh" ]; then
	[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
	meh="$tmp/stage2"
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/compiler-cache" "$seed" build "$root/mehc" --stdlib "$root/stdlib" -o "$meh" --force \
			>/dev/null 2>"$tmp/stage2.log" || {
			cat "$tmp/stage2.log" >&2
			fail "could not build a fresh stage2 compiler"
		}
fi
[ -x "$meh" ] || fail "stage2 compiler not found: $meh"

checkout="$tmp/checkout"
mkdir "$checkout"
git -C "$root" archive --format=tar HEAD | tar -x -C "$checkout" ||
	fail "could not create a temporary checkout"

# The repository has one production controller. Graph-only mode is a private
# test hook that prevents actions from building, installing, packaging or
# publishing.
controllers='
.
'

index=0
for controller in $controllers; do
	index=$((index + 1))
	script="$tmp/$index-script.json"

	if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/$index-script-cache" MEHK_TEST_GRAPH_ONLY=1 \
		MEHK_TEST_CAPTURE_GRAPH="$script" "$meh" build "$checkout/$controller" --force \
		>"$tmp/$index-script.log" 2>&1; then
		cat "$tmp/$index-script.log" >&2
		fail "interpreted graph failed for $controller"
	fi
	[ -s "$script" ] || fail "script graph capture was empty for $controller"
	ruby -rjson -e '
		projects = JSON.parse(File.read(ARGV[0])).fetch("projects")
		abort "captured graph has no projects" unless projects.is_a?(Array) && !projects.empty?
		projects.each { |project| abort "captured project has no module" unless project.fetch("module").is_a?(String) && !project.fetch("module").empty? }
	' "$script" || fail "script graph capture omitted project data for $controller"
done

echo "mehk_controller_parity_test: ok"
