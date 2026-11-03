#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
WORK=$(mktemp -d /tmp/meh-object-namespaces.XXXXXX)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
cp -R "$ROOT/tests/object/namespaces/first" "$ROOT/tests/object/namespaces/second" "$WORK/"
touch "$WORK/mehkfile"
export  MEH_CACHE_DIR="$WORK/cache"
for compiler in "$@"
do
	for order in first second
	do
		if [ "$order" = first ]; then
			cp "$ROOT/tests/object/namespaces/main.meh" "$WORK/main.meh"
		else
			{ printf '@inc second\n@inc first\n'; tail -n +3 "$ROOT/tests/object/namespaces/main.meh"; } > "$WORK/main.meh"
		fi
		taskpolicy -m 4096 "$compiler" build --stdlib "$ROOT/stdlib" "$WORK/main.meh" -o "$WORK/check" --force --workers 1 > "$WORK/build.log" 2>&1 || { cat "$WORK/build.log" >&2; exit 1; }
		taskpolicy -m 4096 "$WORK/check"
	done
	cat > "$WORK/main.meh" <<'MEH'
@inc first
@inc second
fn main() { wrong:second.Symbol = first.Read() }
MEH
	if taskpolicy -m 4096 "$compiler" check --stdlib "$ROOT/stdlib" "$WORK/main.meh" > "$WORK/check.log" 2>&1; then
		echo 'namespace test: distinct module types were treated as identical' >&2
		exit 1
	fi
	grep -Eq 'cannot assign|cannot initialise|requires .*Symbol|type mismatch' "$WORK/check.log" || { cat "$WORK/check.log" >&2; exit 1; }
done
