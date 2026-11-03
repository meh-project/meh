#!/bin/sh
# Builds a macOS installer package for the Meh compiler. The distribution
# presents a "Replace an existing installation" choice (selected by default);
# its preinstall script removes an old tree at $MEH_PREFIX so the payload
# lands on a clean installation, and the payload's own preinstall refuses to
# cover a different version when that choice was turned off. The installer's
# JavaScript blocks the install with an explanatory message when an old
# installation exists but replacement was declined.
#
# Outputs meh-<version>.pkg; MEH_PREFIX, BUILD_DIR, STAGE_DIR and OUTPUT
# override the prefix and intermediate paths.
set -eu
case "$0" in
	*/*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)" ;;
	*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$(command -v "$0")")" && pwd)" ;;
esac
. "$DIST_SCRIPTS_DIR/dist-lib.sh"
if [ "$dist_os" != "darwin" ]; then
	echo "error: macOS packages can only be built on macOS" >&2
	exit 1
fi
dist_build_stage
dist_package_pkg
