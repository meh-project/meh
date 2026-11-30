# Sourced by release and publish, with root set to the Meh checkout.
docs=$root/../meh-docs
fail() { echo "release: $*" >&2; exit 1; }
check_version() {
	printf '%s\n' "$1" | grep -Exq 'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)' || fail "expected vX.Y.Z"
	[ "$(printf %s "$1" | wc -l)" -eq 0 ] || fail 'expected one version'
}
check_revision() {
	repo=$1
	[ "$(git -C "$repo" rev-parse --show-toplevel)" = "$(cd "$repo" && pwd -P)" ] || fail "$repo: expected a checkout"
	changes=$(git -C "$repo" status --porcelain --untracked-files=all) || fail "$repo: cannot inspect worktree"
	[ -z "$changes" ] || fail "$repo: expected a clean worktree"
}
check_local_tag() {
	local_ref=refs/tags/$tag
	head=$(git -C "$1" rev-parse HEAD)
	kind=$(git -C "$1" cat-file -t "$local_ref" 2>/dev/null) || return 1
	[ "$kind" = tag ] && [ "$(git -C "$1" rev-parse "$local_ref^{commit}")" = "$head" ] || fail "$1: expected annotated $tag at $head"
}
# Set remote_exists after checking both the tag object and its peeled commit.
check_remote_tag() {
	repo=$1
	name=meh
	[ "$repo" != "$docs" ] || name=meh-docs
	for field in url pushurl; do
		url=$(git -C "$repo" config --get-all "remote.origin.$field") || {
			[ "$field" = pushurl ] && continue
			fail "$repo: expected origin"
		}
		case ${url%.git} in https://github.com/meh-project/"$name"|git@github.com:meh-project/"$name"|ssh://git@github.com/meh-project/"$name") ;;
		*) fail "$repo: expected origin github.com/meh-project/$name" ;; esac
	done
	remote_exists=no
	ref=refs/tags/$tag
	rows=$(git -C "$repo" ls-remote origin "$ref" "$ref^{}" 2>/dev/null) || fail "$repo: could not check origin for $tag"
	[ -n "$rows" ] || return 0
	head=$(git -C "$repo" rev-parse HEAD)
	peeled=$(printf '%s\n' "$rows" | awk -v ref="$ref^{}" '$2==ref {print $1}')
	[ "$peeled" = "$head" ] || fail "$repo: expected remote annotated $tag at $head"
	remote_exists=yes
}
check_remote_pair() {
	for repo in "$root" "$docs"; do
		check_remote_tag "$repo"
		[ "$remote_exists" = yes ] || fail "$repo: expected $tag on origin"
	done
}
