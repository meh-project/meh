#!/bin/sh
# Builds a signed, notarized macOS distribution: a codesigned tarball and a
# signed, notarized and stapled .pkg. This is the strict release path — it
# fails rather than ship unsigned artifacts, so every certificate and the
# notarization credentials must be available before it builds:
#
#   - a Developer ID Application identity (for the tarball's binary): read from
#     the login keychain or overridden with MEH_SIGNING_IDENTITY
#   - a Developer ID Installer identity (for the package): read from the login
#     keychain or overridden with MEH_INSTALLER_IDENTITY
#   - MEH_APPLE_ID, MEH_TEAM_ID and MEH_APP_PASSWORD, to notarize the package
#
# Both artifacts are verified afterwards (codesign --verify for the binary,
# spctl / pkgutil / stapler for the package) and the run fails if anything is
# not genuine. Use scripts/dist-tarball.sh / dist-pkg.sh directly for an
# unsigned or incremental build.
#
# With a release tag argument, the artifacts are also uploaded to that GitHub
# release with gh (which must be authenticated):
#
#   scripts/dist-signed-darwin.sh            # build + verify only
#   scripts/dist-signed-darwin.sh v0.25.0    # ... then attach them to v0.25.0
#
# MEH_PREFIX, BUILD_DIR, STAGE_DIR, TARBALL_OUTPUT and PKG_OUTPUT set the
# prefix and intermediate paths as in the other dist scripts.
set -eu
case "$0" in
	*/*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)" ;;
	*) DIST_SCRIPTS_DIR="$(cd "$(dirname "$(command -v "$0")")" && pwd)" ;;
esac
. "$DIST_SCRIPTS_DIR/dist-lib.sh"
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
if [ -z "${MEH_APPLE_ID:-}" ] || [ -z "${MEH_TEAM_ID:-}" ] || [ -z "${MEH_APP_PASSWORD:-}" ]; then
	echo "error: notarization requires MEH_APPLE_ID, MEH_TEAM_ID and MEH_APP_PASSWORD" >&2
	exit 1
fi

tag="${1:-}"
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

dist_verify_pkg "$pkg"

echo
echo "produced:"
echo "  $tarball"
echo "  $pkg"
if [ -n "$tag" ]; then
	echo "==> attaching to GitHub release $tag"
	gh release upload "$tag" "$tarball" "$pkg"
	echo "done: uploaded to $tag"
else
	echo "run with a release tag to upload, e.g.: $0 v$dist_version"
fi
