#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: block_comments_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
work=$(mktemp -d /tmp/meh-block-comments.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else echo "Block comment artefacts: $work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$work/cache"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$root/tests/toolchain/fixtures/block_comments/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$work/check" > "$work/build.log" 2>&1 || { cat "$work/build.log" >&2; exit 1; }
	MEH_LEAK=1 "$bound" -k 2 15 "$work/check" > "$work/out" 2> "$work/err" || { cat "$work/out" "$work/err" >&2; exit 1; }
	printf 'block comments passed\n' | cmp - "$work/out"
	grep -q '^meh leak report: 0 object(s) never freed' "$work/err"
done
cat > "$work/script.meh" <<'MEH'
/* standalone
   multiline */
fn/* name */ value() int64 { ret 12/* dividend */ / 3 }
fn main()
{
	/* body */ n = value()
	n /=/* divisor */ 2
	println("{} {}", n, "/* quoted */")
}
MEH
"$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$work/script.meh" > "$work/out" 2> "$work/err" || { cat "$work/out" "$work/err" >&2; exit 1; }
printf '2 /* quoted */\n' | cmp - "$work/out"
printf '\n  /* unfinished\n' > "$work/bad.meh"
for command in check script; do
	if "$bound" -k 2 30 "$compiler" "$command" "$work/bad.meh" --stdlib "$root/stdlib" > "$work/out" 2> "$work/err"; then echo "accepted unterminated comment: $command" >&2; exit 1; fi
	grep -q 'unterminated block comment' "$work/err"
	grep -q '2:3' "$work/err"
done
echo 'Block comments: native, LLVM, script and formatting passed'
