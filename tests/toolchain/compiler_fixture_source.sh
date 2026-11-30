#!/bin/sh

# SOURCE_ROOT may be a frozen checkout from before the source groups.
compiler_fixture_source() {
	if [ -f "$1/mehc/sources.meh" ]; then
		printf '%s\n' "$1/mehc/$2"
	else
		printf '%s\n' "$1/mehc/${2##*/}"
	fi
}
