#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEHC:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-location.XXXXXX")
tmp=$(CDPATH= cd -- "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "cache_location_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "self-hosted compiler not found"
mkdir -p "$tmp/one" "$tmp/two"
unset MEH_CACHE_DIR
export HOME="$tmp/home"
if [ "$(uname -s)" = Darwin ]; then
	cache="$HOME/Library/Caches/meh"
	if [ "$(uname -m)" = arm64 ] || [ "$(uname -m)" = aarch64 ]; then target_leaf=darwin-arm64; else target_leaf=darwin-x86_64; fi
else
	export XDG_CACHE_HOME="$tmp/xdg"
	cache="$XDG_CACHE_HOME/meh"
	if [ "$(uname -m)" = arm64 ] || [ "$(uname -m)" = aarch64 ]; then target_leaf=linux-arm64; else target_leaf=linux-x86_64; fi
fi

for project in one two; do
	cat >"$tmp/$project/main.meh" <<'MEH'
fn main() { println("cache location") }
MEH
	"$compiler" \
		build --stdlib "$root/stdlib" "$tmp/$project/main.meh" -o "$tmp/$project/app" --force >/dev/null
	[ -d "$cache/build$tmp/$project/$target_leaf" ] || fail "did not create target cache below mirrored $project root"
	[ -s "$cache/build$tmp/$project/$target_leaf/app.entry" ] || fail "did not publish a complete cache entry"
	[ ! -e "$tmp/$project/.meh" ] || fail "created source-tree cache for $project"
	if [ "$(uname -s)" = Darwin ] && { [ "$(uname -m)" = arm64 ] || [ "$(uname -m)" = aarch64 ]; }; then
		file "$tmp/$project/app" | grep -q 'arm64' || fail "native build did not target the Apple Silicon host"
	fi
done

ln -s "$tmp/one" "$tmp/alias"
"$compiler" build --stdlib "$root/stdlib" "$tmp/alias/main.meh" -o "$tmp/one/app" >"$tmp/alias-build.log" 2>&1
grep -Fq 'up to date (cached)' "$tmp/alias-build.log" || fail "symlink build did not reuse the physical project cache"
[ ! -e "$cache/build$tmp/alias" ] || fail "symlink build created a separate cache"
"$compiler" cache "$tmp/alias" >"$tmp/alias-list.log"
grep -Fq "$target_leaf" "$tmp/alias-list.log" || fail "symlink cache lookup missed the physical project cache"
(cd "$tmp/alias" && "$compiler" cache) >"$tmp/cwd-list.log"
cmp "$tmp/alias-list.log" "$tmp/cwd-list.log" || fail "working-directory cache lookup disagreed with symlink lookup"
"$compiler" cache clear "$tmp/alias" >/dev/null
[ ! -e "$cache/build$tmp/one/$target_leaf/app.entry" ] || fail "cache clear did not remove selected project cache"
[ -d "$cache/build$tmp/two" ] || fail "cache clear removed another project cache"

echo "central build cache location: ok"
