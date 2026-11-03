#!/bin/sh
# Builds the self-hosted Meh compiler and packages the install as
# meh-<version>-<os>-<arch>.tar.gz. The archive holds a single meh/ root, so
# unpacking into the filesystem places it under /usr/local/meh:
#
#   sudo tar -xzf meh-<version>-<os>-<arch>.tar.gz -C /
#
# The shipped compiler is the final self-hosted mehc (built by mehc, never the
# C++ seed), so the tree is bin/mehc, bin/mehshape, bin/meh-uninstall, shared
# libraries in lib/, standard library modules and runtime support, plus docs/.
# The toolchain (a C++ compiler and linker, and libstdc++ for cross-builds) is
# not bundled; see docs/getting-started.md for the prerequisites per OS.
#
# MEH_PREFIX changes the install location (e.g. /opt/meh); BUILD_DIR, STAGE_DIR
# and OUTPUT override the intermediate directories and tarball path.
set -eu
case "$0" in
	*/*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)" ;;
	*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$(command -v "$0")")" && pwd)" ;;
esac
. "$DIST_SCRIPTS_DIR/dist-lib.sh"
dist_build_stage
dist_package_tarball
