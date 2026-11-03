#!/bin/sh
set -eu
ulimit -c 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: set_defaults_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-set-defaults.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Set default artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
case "${MEH_SET_POLICY:-normal}" in
	normal) set -- ;;
	debug) set -- --debug-info ;;
	sanitised) set -- --sanitize=undefined ;;
	*) printf 'unknown set test policy\n' >&2; exit 1 ;;
esac
source="$root/tests/toolchain/fixtures/set_defaults/main.meh"
cat > "$tmp/nil-add.meh" <<'MEH'
fn main() { values:set[string]? = nil; values.add("item") }
MEH
cat > "$tmp/manual-channel.meh" <<'MEH'
variant DefaultSet { Values(values:set[int64]); Empty }
@manual fn manual()
{
	values:set[int64]
	values.add(3)
	if !values.contains(3) { exit(1) }
	free(values)
	missing:set[int64]? = nil
	free(missing)
}
fn main() int64
{
	manual()
	_ = DefaultSet.Empty()
	_ = DefaultSet.Values(new(set[int64]))
	choice:DefaultSet
	match choice
	{
		Values(values): { values.add(5); if !values.contains(5) { ret 3 } }
		Empty(): { ret 4 }
	}
	channel = new(chan[set[int64]], 1)
	channel.close()
	values = channel.recv()
	if len(values) != 0 or values.contains(3) { ret 1 }
	values.delete(3)
	for value = values { _ = value; ret 2 }
	println("manual and channel sets passed")
	ret 0
}
MEH
for backend in '' llvm; do
	for fixture in defaults manual-channel nil-add; do
		input="$source"; [ "$fixture" = defaults ] || input="$tmp/$fixture.meh"
		if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$input" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force "$@" -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		status=0
		MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 15 "$tmp/check" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
		if [ "$fixture" = nil-add ]; then
			[ "$status" = 134 ] && grep -Fq 'cannot add to nil set' "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
		else
			[ "$status" = 0 ] || { cat "$tmp/stdout" "$tmp/stderr" >&2; printf 'Set fixture exited %s\n' "$status" >&2; exit 1; }
			expected='set defaults passed'; [ "$fixture" = defaults ] || expected='manual and channel sets passed'
			printf '%s\n' "$expected" | cmp - "$tmp/stdout"
			printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/stderr"
		fi
	done
	printf 'Set defaults: %s passed\n' "${backend:-native}"
done
for target in string uint64 int32; do
	for form in initialiser assignment; do
		statement="wrong:set[$target]? = values"
		diagnostic='cannot initialise'
		if [ "$form" = assignment ]; then statement="wrong:set[$target]?; wrong = values"; diagnostic='cannot assign'; fi
		printf 'fn main() { values = new(set[int64]); %s; _ = wrong }\n' "$statement" > "$tmp/incompatible.meh"
		for backend in '' llvm; do
			if MEH_BACKEND="$backend" "$bound" -k 5 30 "$compiler" build "$tmp/incompatible.meh" --stdlib "$root/stdlib" --force -o "$tmp/rejected" > "$tmp/reject.log" 2>&1; then
				echo "accepted incompatible set[$target] $form" >&2; exit 1
			fi
			grep -Fq "$diagnostic" "$tmp/reject.log" || { cat "$tmp/reject.log" >&2; exit 1; }
		done
	done
done
# The interpreter owns its Value graph and forbids explicit ownership operations.
sed '/free(Global)/d' "$source" > "$tmp/script.meh"
"$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$tmp/script.meh" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
printf 'set defaults passed\n' | cmp - "$tmp/stdout"
test ! -s "$tmp/stderr"
if "$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$tmp/nil-add.meh" > "$tmp/stdout" 2> "$tmp/stderr"; then echo 'script accepted nil set add' >&2; exit 1; fi
grep -Fq 'cannot add to nil set' "$tmp/stderr" || { cat "$tmp/stderr" >&2; exit 1; }
printf 'Set defaults: script passed\n'
