#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-mehk-owned.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Declared output artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
export MEH_CACHE_DIR="$tmp/cache"
cat > "$tmp/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/owned-output")
	b = p.Binary("probe")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
printf 'fn main() int64 { ret 17 }\n' > "$tmp/main.meh"
printf 'previous declared output\n' > "$tmp/probe"
"$compiler" build "$tmp" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
status=0; "$tmp/probe" || status=$?
[ "$status" = 17 ]
# Explicit output paths still need a record or --force before replacement.
printf 'user output\n' > "$tmp/foreign"
cp "$tmp/foreign" "$tmp/expected"
if "$compiler" build "$tmp" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib -o "$tmp/foreign" > "$tmp/foreign.log" 2>&1; then
	printf 'Unowned explicit output was overwritten\n' >&2; exit 1
fi
rg -q 'already exists' "$tmp/foreign.log"
cmp "$tmp/foreign" "$tmp/expected"
printf 'Declared output refresh and explicit output guard passed\n'
# Declared outputs remain owned across unchanged, changed and missing outputs.
for phase in repeat tampered changed missing no-record; do
	case "$phase" in
		tampered) printf 'tampered declared output\n' > "$tmp/probe" ;;
		changed) printf 'fn main() int64 { ret 23 }\n' > "$tmp/main.meh" ;;
		missing) rm "$tmp/probe" ;;
		no-record) rm -rf "$tmp/cache"; printf 'stale declared output\n' > "$tmp/probe" ;;
	esac
	"$compiler" build "$tmp" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib > "$tmp/$phase.log" 2>&1 || { cat "$tmp/$phase.log" >&2; exit 1; }
	status=0; "$tmp/probe" || status=$?
	expected=23; case "$phase" in repeat|tampered) expected=17 ;; esac
	[ "$status" = "$expected" ]
done
# A failed selected producer must preserve the previously published image and
# complete records, even though the plan is authorised to refresh its output.
cp "$tmp/probe" "$tmp/previous"
mkdir -p "$tmp/cache"
find "$tmp/cache" -name '*.entry' -type f -exec shasum -a 256 {} + | sort > "$tmp/records"
cat > "$tmp/failing-linker" <<'LINK'
#!/bin/sh
printf 'deliberate declared-output linker failure\n' >&2
exit 71
LINK
chmod +x "$tmp/failing-linker"
printf 'fn main() int64 { ret 29 }\n' > "$tmp/main.meh"
if "$compiler" build "$tmp" --stdlib "$stdlib" --runtime none --shared-runtime embedded --static-stdlib --linker "$tmp/failing-linker" > "$tmp/failed.log" 2>&1; then
	printf 'Failed linker was accepted\n' >&2; exit 1
fi
rg -q 'deliberate declared-output linker failure' "$tmp/failed.log"
cmp "$tmp/probe" "$tmp/previous"
find "$tmp/cache" -name '*.entry' -type f -exec shasum -a 256 {} + | sort > "$tmp/records-after"
cmp "$tmp/records" "$tmp/records-after"
cmp "$tmp/foreign" "$tmp/expected"
printf 'Repeated, changed, missing and record-free declared outputs and failed publication passed\n'
