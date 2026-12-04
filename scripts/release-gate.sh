#!/bin/sh
# Run release acceptance and archive verification gates independently of ./package and ./release.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
. "$root/scripts/release-repos.sh"
[ "$#" = 1 ] || fail 'usage: scripts/release-gate.sh vX.Y.Z'
tag=$1
check_version "$tag"
for repo in "$root" "$docs"; do
	check_revision "$repo"
	check_local_tag "$repo" || fail "$repo: missing annotated $tag"
done
[ "$("$root/scripts/source-version.sh" "$root")" = "$tag" ] || fail "$root: expected compiler version $tag"
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-release-gate.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
"${MEHC:-mehc}" build "$root/mehc" --static-runtime --static-stdlib --stdlib "$root/stdlib" --force -o "$work/builder"
"$root/scripts/check-cross-targets.sh" --check-docs "$work/builder"
"$root/scripts/release-acceptance.sh" "$work/builder"
"$root/publish" --check "$tag"
