#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mehc=${MEHC:-$root/mehc/mehc}
stdlib=${STDLIB:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-profile-stop.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "$mehc"

fail()
{
	echo "profile_stop_link: $*" >&2
	exit 1
}

[ -x "$mehc" ] || fail "compiler not found: $mehc"
cat >"$tmp/main.meh" <<'EOF'
@inc os

fn main()
{
	os.ProfileStop()
}
EOF

for mode in default symbols
do
	output=$tmp/profile-stop-$mode
	if [ "$mode" = default ]; then
		MEH_CACHE_DIR="$tmp/cache-$mode" MEHPROCS=1 "$mehc" build "$tmp/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
			-o "$output" --force >/dev/null || fail "explicit ProfileStop did not link"
	else
		MEH_CACHE_DIR="$tmp/cache-$mode" MEHPROCS=1 "$mehc" build "$tmp/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
			--profile-symbols -o "$output" --force >/dev/null || fail "explicit ProfileStop did not link with --profile-symbols"
	fi
	object_symbols=$("$object_inspector" "$output") || exit 1
	printf '%s\n' "$object_symbols" | grep -Eq '(^|[[:space:]])_?meh_profile_disable$' ||
		fail "explicit ProfileStop omitted meh_profile_disable in $mode mode"
done

echo "profile stop linking: ok"
