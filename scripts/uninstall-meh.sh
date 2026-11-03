#!/bin/sh
# Removes a Meh installation. Refuses to delete anything that is not a meh
# root, and requires confirmation unless --force is given.
# Usage: meh-uninstall [--force] [prefix]
# The default prefix is /usr/local/meh.
set -eu

force=0
prefix=/usr/local/meh
for arg in "$@"; do
	case "$arg" in
		--force) force=1 ;;
		*) prefix="$arg" ;;
	esac
done
case "$prefix" in
	*/) prefix="${prefix%/}" ;;
esac
if [ "$(basename "$prefix")" != "meh" ]; then
	echo "error: refusing to remove '$prefix': expected a meh root (ends in /meh)" >&2
	exit 1
fi
if [ ! -d "$prefix" ]; then
	echo "no meh installation at $prefix"
	exit 0
fi
if [ "$force" != 1 ]; then
	echo "this removes $prefix and everything in it; rerun with --force to confirm" >&2
	exit 1
fi
rm -rf "$prefix"
echo "removed $prefix"
