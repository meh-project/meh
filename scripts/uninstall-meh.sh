#!/bin/sh
# Installed with the compiler. Only remove Meh's own tree, PATH entry and receipt.
set -eu
force=no
prefix=/usr/local/meh
for arg do
	case $arg in --force) force=yes ;; /*/meh) prefix=$arg ;; *) echo 'usage: meh-uninstall [--force] [/absolute/prefix/meh]' >&2; exit 2 ;; esac
done
case $prefix/ in *//*|*/../*|*/./*) echo "$prefix: expected a canonical absolute path" >&2; exit 2 ;; esac
# Follow no prefix components. A symlink inside the tree is removed as a link.
parent=$prefix
while [ "$parent" != / ]; do
	[ ! -L "$parent" ] || { echo "$parent: expected a real Meh installation directory" >&2; exit 1; }
	parent=$(dirname "$parent")
done
[ -e "$prefix" ] || exit 0
[ ! -L "$prefix/bin" ] && [ -f "$prefix/bin/mehc" ] && [ ! -L "$prefix/bin/mehc" ] &&
	{ [ -f "$prefix/bin/mob" ] || [ -f "$prefix/lib/meh_runtime.meh" ] || [ -d "$prefix/stdlib/os" ] || [ -d "$prefix/stdlib/runtime" ]; } ||
	{ echo "$prefix: expected a recognisable Meh installation" >&2; exit 1; }
[ "$force" = yes ] || { echo "Run meh-uninstall --force to remove $prefix." >&2; exit 1; }
rm -rf -- "$prefix"
case $prefix in
*/usr/local/meh)
	volume=${prefix%/usr/local/meh}
	entry=$volume/private/etc/paths.d/meh
	if [ ! -L "$volume/private" ] && [ ! -L "$volume/private/etc" ] && [ ! -L "$volume/private/etc/paths.d" ] &&
		[ ! -L "$entry" ] && [ -f "$entry" ] && printf '/usr/local/meh/bin\n' | cmp -s - "$entry"; then rm -f "$entry"; fi
	if pkgutil --volume "${volume:-/}" --pkg-info se.meh.compiler >/dev/null 2>&1; then
		pkgutil --volume "${volume:-/}" --forget se.meh.compiler >/dev/null
	fi ;;
esac
