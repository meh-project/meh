#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-member-type-walk.XXXXXX")
cleanup() {
	if [[ $? == 0 ]]; then rm -rf "$tmp"
	else echo "member type walk evidence: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf 'member type walks ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
fixture="$root/tests/toolchain/fixtures/member_type_walk/main.meh"

for backend in llvm darwin-arm64; do
	if ! env MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" MEHPROCS=1 \
		"$timeout" -k 2 90 "$compiler" build "$fixture" \
		--stdlib "$stdlib" --workers=1 --runtime full --static-runtime --static-stdlib --force \
		-o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		exit 1
	fi
	if ! env MEH_LEAK=1 MEHPROCS=1 "$timeout" -k 2 10 "$tmp/$backend" \
		> "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		exit 1
	fi
	cmp "$tmp/expected.stdout" "$tmp/$backend.stdout"
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"
done

for backend in llvm darwin-arm64; do
	negative="$tmp/moved-after-member.meh"
	cat > "$negative" <<'MEH'
fn main()
{
	value = "moved receiver"
	text = move(value).str().str()
	println(value)
}
MEH
	line=5
	set +e
	env MEH_BACKEND="${backend#darwin-arm64}" MEH_BACKEND_OBJECT_ONLY=1 MEH_CACHE_DIR="$tmp/negative-cache-$backend" \
		"$timeout" -k 2 60 "$compiler" build "$negative" -o "$tmp/rejected-$backend.o" \
		--stdlib "$stdlib" --force > "$tmp/negative-$backend.log" 2>&1
	rc=$?
	set -e
	if [[ $rc -eq 0 || $rc -eq 124 || $rc -eq 137 || -e "$tmp/rejected-$backend.o" ]] ||
		! grep -Fq "$negative:$line" "$tmp/negative-$backend.log" ||
		! grep -Fq "use of moved value 'value'" "$tmp/negative-$backend.log"; then
		cat "$tmp/negative-$backend.log" >&2
		echo "member type walk: $backend did not preserve moved-receiver diagnostics" >&2
		exit 1
	fi
done

for suffix in stdout stderr; do
	cmp "$tmp/llvm.$suffix" "$tmp/darwin-arm64.$suffix"
done
echo 'member type walks: deep string receivers, moved receivers, class/interface methods and callback fields pass'
