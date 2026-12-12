#!/bin/sh
# Build the legacy standalone distribution locally. A tag delegates publication
# of the complete asset set to the paired coordinator.
set -eu
case "$0" in
	*/*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)" ;;
	*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$(command -v "$0")")" && pwd)" ;;
esac
. "$DIST_SCRIPTS_DIR/dist-lib.sh"
if [ "$#" -gt 0 ]; then exec "$dist_root/publish" "$@"; fi
if [ "$dist_os" != "darwin" ]; then
	echo "error: signed macOS packages can only be built on macOS" >&2
	exit 1
fi

if [ "${MEH_SKIP_SIGNING:-0}" = 1 ]; then
	echo "error: signed distribution cannot use MEH_SKIP_SIGNING" >&2
	exit 1
fi
export MEH_REQUIRE_SIGNING=1 MEH_REQUIRE_NOTARIZATION=1

# Fail fast when the signing prerequisites are not complete.
if [ -z "$(dist_resolve_identity application)" ]; then
	echo "error: no Developer ID Application identity; import the certificate or set MEH_SIGNING_IDENTITY" >&2
	exit 1
fi
if [ -z "$(dist_resolve_identity installer)" ]; then
	echo "error: no Developer ID Installer identity; import the certificate or set MEH_INSTALLER_IDENTITY" >&2
	exit 1
fi
export MEH_NOTARY_PROFILE=${MEH_NOTARY_PROFILE:-Meh}
dist_build_stage

tarball="${TARBALL_OUTPUT:-$dist_root/meh-$dist_version-$dist_os-$dist_arch.tar.gz}"
pkg="${PKG_OUTPUT:-$dist_root/meh-$dist_version.pkg}"
export TARBALL_OUTPUT="$tarball"
export PKG_OUTPUT="$pkg"
dist_package_tarball
dist_package_pkg

echo "==> verifying the tarball binary"
codesign --verify --strict "$dist_root_dir/bin/mehc"
codesign --verify --strict "$dist_root_dir/bin/mob"
codesign --verify --strict "$dist_root_dir/bin/mehdoc"
codesign --verify --strict "$dist_root_dir/bin/mehdep"
codesign --verify --strict "$dist_root_dir/bin/mehprof"
codesign --verify --strict "$dist_root_dir/bin/mehloc"
codesign --verify --strict "$dist_root_dir/bin/mehlange"
codesign --verify --strict "$dist_root_dir/bin/ms"

dist_verify_pkg "$pkg"

echo
echo "produced:"
echo "  $tarball"
echo "  $pkg"
