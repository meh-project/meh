#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-paired-release.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export RELEASE_FIXTURE=$tmp TMPDIR=$tmp
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_COMMITTER_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_EMAIL=test@example.invalid
host_compiler=${MEHC:-mehc}
export MEH_PLUGIN_DIR=$tmp/plugins MEHC=$tmp/bin/fixture-compiler MEH_TEAM_ID=FIXTURE123
export MEH_SIGNING_IDENTITY=fixture MEH_INSTALLER_IDENTITY=fixture
export MEH_CACHE_DIR="$tmp/cache"
mkdir -p "$tmp/bin" "$tmp/meh/docs" "$tmp/meh/stdlib/runtime" "$tmp/meh/mehc" "$tmp/meh-docs/reference" "$tmp/meh-docs/scripts"
cp "$root/release" "$root/package" "$root/publish" "$tmp/meh/"
cp -R "$root/scripts" "$tmp/meh/"
cp "$root/../meh-docs/"{package,publish} "$tmp/meh-docs/"
cp "$root/../meh-docs/scripts/check-links.meh" "$tmp/meh-docs/scripts/"
touch "$tmp/meh-docs/scripts/generate-reference.meh"
for p in LICENSE README.md spec.md; do echo "fixture $p" > "$tmp/meh-docs/$p"; done
for p in README.md getting-started.md installation.md; do echo "fixture $p" >"$tmp/meh/docs/$p"; done
echo reference >"$tmp/meh/stdlib/runtime/reference.txt"
echo reference >"$tmp/meh-docs/reference/index.md"
printf '{}\n' >"$tmp/meh-docs/reference/stdlib.json"
cp "$root/tests/toolchain/release/compiler.sh" "$MEHC"
cp "$root/tests/toolchain/release/github.sh" "$tmp/bin/gh"
for repo in meh meh-docs; do
	cd "$tmp/$repo"
	git init -qb main
	printf '/dist/\n/build/\n' > .gitignore
	git add . && git commit -qm fixture
	git tag -a v1.0.0 -m initial
	git init --bare -q "$tmp/$repo.git"
	url=https://github.com/meh-project/$repo.git
	git config --global "url.file://$tmp/$repo.git.insteadOf" "$url"
	git remote add origin "$url"
	git push -q origin main v1.0.0
done
cd "$tmp/meh"
echo next >revision
git add revision && git commit -qm next
# Reuse the actual host checker when the fixture compiler receives its build.
"$host_compiler" build "$root/scripts/releasing" --static-runtime --static-stdlib --stdlib "$root/stdlib" -o "$tmp/bin/check-release"
# The compiler fixture has no language implementation for the self-host and memory suites.
printf '#!/bin/sh\ntest -x "$1"\n' >scripts/release-acceptance.sh
git add scripts/release-acceptance.sh && git commit -qm 'Substitute the full compiler gates in the transport fixture'
export PATH="$tmp/bin:$PATH"
cat >"$tmp/bin/codesign" <<'MOCK'
#!/bin/sh
case "$1" in
--force) for last do :; done; exec /usr/bin/codesign --force -s - "$last" ;;
--verify) for last do :; done; exec /usr/bin/codesign --verify --strict "$last" ;;
*) exec /usr/bin/codesign "$@" ;;
esac
MOCK
cat >"$tmp/bin/productbuild" <<'MOCK'
#!/bin/bash
args=()
while (($#)); do case $1 in --sign) shift 2 ;; *) args+=("$1"); shift ;; esac; done
exec /usr/bin/productbuild "${args[@]}"
MOCK
cat >"$tmp/bin/pkgutil" <<'MOCK'
#!/bin/sh
if [ "$1" = --check-signature ]; then echo '  1. Developer ID Installer: Fixture (FIXTURE123)'; else exec /usr/sbin/pkgutil "$@"; fi
MOCK
cat >"$tmp/bin/xcrun" <<'MOCK'
#!/bin/sh
case "$1 $2" in
'notarytool submit') printf '%s\n' '<plist version="1.0"><dict><key>status</key><string>Accepted</string></dict></plist>' ;;
'stapler validate') test ! -f "$RELEASE_FIXTURE/reject-ticket" ;;
'stapler staple') exit 0 ;;
*) exec /usr/bin/xcrun "$@" ;;
esac
MOCK
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/spctl"
chmod +x "$tmp/bin/"*
reject() {
	local want=$1; shift
	if "$@" >"$tmp/rejection" 2>&1; then echo "accepted; expected $want" >&2; exit 1; fi
	grep -Fq "$want" "$tmp/rejection" || { tail -25 "$tmp/rejection" >&2; exit 1; }
}
tag=v1.0.1
git -C "$tmp/meh-docs" tag -a "$tag" -m temporary
git -C "$tmp/meh-docs" push -q origin "$tag"
# Simulate a conflicting *remote* release, then restore the original fixture.
git -C "$tmp/meh-docs" -c commit.gpgSign=false commit --allow-empty -qm conflict
reject "expected annotated $tag" ./release "$tag"
git -C "$tmp/meh-docs" tag -d "$tag" >/dev/null
reject "expected remote annotated $tag" ./release "$tag"
git -C "$tmp/meh-docs" checkout -q --detach v1.0.0
git -C "$tmp/meh-docs.git" update-ref -d "refs/tags/$tag"
[ ! -f "$tmp/meh.git/refs/tags/$tag" ]
cat >"$tmp/meh-docs.git/hooks/pre-receive" <<'HOOK'
#!/bin/sh
exit 1
HOOK
chmod +x "$tmp/meh-docs.git/hooks/pre-receive"
reject "push of $tag failed" ./release "$tag"
[ "$(git -C "$tmp/meh.git" rev-parse "$tag^{}")" = "$(git rev-parse HEAD)" ]
[ "$(git -C "$tmp/meh-docs" rev-parse "$tag^{}")" = "$(git -C "$tmp/meh-docs" rev-parse 'v1.0.0^{}')" ]
rm "$tmp/meh-docs.git/hooks/pre-receive"
mkdir -p "$tmp/github"; touch "$tmp/github/interrupt"
reject 'upload failed' ./release "$tag"
jq -e .draft "$tmp/github/release" >/dev/null
./publish --check "$tag"
touch "$tmp/reject-ticket"
reject 'valid stapled ticket' ./publish --check "$tag"
rm "$tmp/reject-ticket"
# Compare simulated remote and local conflicts independently.
asset=$(ls "$tmp/github/assets" | head -1)
cp "$tmp/github/assets/$asset" "$tmp/saved"
printf wrong >>"$tmp/github/assets/$asset"
reject 'expected uploaded asset' ./publish "$tag"
mv "$tmp/saved" "$tmp/github/assets/$asset"
tarball=dist/meh-1.0.1-darwin-arm64.tgz
mkdir "$tmp/tamper"
cp "$tarball" "$tmp/original"
tar xzf "$tarball" -C "$tmp/tamper"
cp "$tmp/tamper/meh/bin/mehc" "$tmp/tamper/meh/docs/.hidden"
tar czf "$tarball" -C "$tmp/tamper" meh
reject 'docs/.hidden' ./publish --check "$tag"
rm "$tmp/tamper/meh/docs/.hidden"
sed -i '' 's/v1.0.1/v9.9.9/' "$tmp/tamper/meh/stdlib/runtime/manifest.json"
tar czf "$tarball" -C "$tmp/tamper" meh
reject 'expected module grimdork.net/stdlib/runtime at v1.0.1' ./publish --check "$tag"
mv "$tmp/original" "$tarball"
echo stale >>"$tmp/meh-docs/reference/index.md"
reject 'expected a clean worktree' ./publish "$tag"
reject 'expected generated reference' "$tmp/meh-docs/package" --check
git -C "$tmp/meh-docs" restore reference/index.md
rm "$tmp/github/interrupt"
"$tmp/meh-docs/publish" "$tag"
jq -e '.draft == false' "$tmp/github/release" >/dev/null
(cd "$tmp/github/assets" && shasum -sc SHA256SUMS >/dev/null)
[ "$(ls "$tmp/github/assets" | wc -l)" -eq 24 ]
echo 'paired release: checked seven targets, two native products, conflicts, interrupted pushes and uploads, and publication'
