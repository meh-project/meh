#!/bin/sh
set -eu
export MEH_BACKEND=llvm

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

MEH_CACHE_DIR="$tmp/ir-cache" MEHPROCS=1 "$mehc" emit-ir "$tmp/main.meh" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
	-o "$tmp/main.ll" --force >/dev/null || fail "could not emit ProfileStop IR"
profile_symbol=$(awk '
/^define internal void @mehfn.profileDisable\(\)/ { active=1; next }
active && /call void @f[0-9]+\(\)/ {
	symbol=$0
	sub(/^.*call void @/, "", symbol)
	sub(/\(\).*$/, "", symbol)
}
active && /^}/ { print symbol; exit }
' "$tmp/main.ll")
[ -n "$profile_symbol" ] || fail "ProfileStop did not call an anonymised native profiler symbol"

for shards in 1 2
do
	output=$tmp/profile-stop-$shards
	if [ "$shards" = 1 ]; then
		MEH_CACHE_DIR="$tmp/cache-$shards" MEHPROCS=1 "$mehc" build "$tmp/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
			-o "$output" --force >/dev/null || fail "explicit ProfileStop did not link"
	else
		MEH_CACHE_DIR="$tmp/cache-$shards" MEHPROCS=1 MEH_LLVM_SHARDS=$shards "$mehc" build "$tmp/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
			-o "$output" --force >/dev/null || fail "explicit ProfileStop did not link with $shards LLVM shards"
	fi
	object_symbols=$("$object_inspector" "$output") || exit 1
	printf '%s\n' "$object_symbols" | grep -Eq "(^|[[:space:]])_?$profile_symbol$" ||
		fail "explicit ProfileStop omitted native profiler symbol $profile_symbol with $shards LLVM shards"
done

echo "profile stop linking: ok"
