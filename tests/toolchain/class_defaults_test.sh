#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: class_defaults_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-class-defaults.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Class default artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks.expected"
for backend in '' llvm; do
	for fixture in defaults zero; do
		printf 'Class defaults: %s/%s\n' "${backend:-native}" "$fixture"
		source="$root/tests/toolchain/fixtures/class_defaults/main.meh"; expected='class defaults passed'
		if [ "$fixture" = zero ]; then source="$root/tests/lang/zero_values.meh"; expected='zero values ok'; fi
		if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$source" --stdlib "$root/stdlib" \
			--runtime full --static-runtime --static-stdlib --force -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		status=0
		MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 15 "$tmp/check" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
		if [ "$status" -ne 0 ]; then cat "$tmp/stdout" "$tmp/stderr" >&2; printf 'Runtime exited %s\n' "$status" >&2; exit 1; fi
		printf '%s\n' "$expected" | cmp - "$tmp/stdout"
		cmp "$tmp/leaks.expected" "$tmp/stderr"
	done
done
"$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$root/tests/script/class_defaults.meh" > "$tmp/stdout" 2> "$tmp/stderr" || { cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; }
printf 'script class defaults passed\n' | cmp - "$tmp/stdout"
test ! -s "$tmp/stderr"
for signature in int64 string 'error,error' 'int64,error'; do
	printf 'class Invalid {\n fn init() %s {}\n}\nfn main() {}\n' "$signature" > "$tmp/invalid.meh"
	if "$compiler" check "$tmp/invalid.meh" --stdlib "$root/stdlib" > "$tmp/rejected" 2>&1; then echo "accepted init return signature: $signature" >&2; exit 1; fi
	grep -Fq 'init must return nothing or exactly one error' "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
	grep -Fq "$tmp/invalid.meh:2:1: error:" "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
done
cat > "$tmp/direct.meh" <<'MEH'
class Fallible { fn init() error { ret nil } }
fn main() { value:Fallible; _ = value.init() }
MEH
if "$compiler" check "$tmp/direct.meh" --stdlib "$root/stdlib" > "$tmp/rejected" 2>&1; then echo 'accepted direct fallible init call' >&2; exit 1; fi
grep -Fq "a fallible init must be called through 'value, err = new Class(...)'" "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
for declaration in 'value = new Fallible' 'value:Fallible = new Fallible' '_ = new Fallible'; do
	printf 'class Fallible { fn init() error { ret nil } }\nfn main() { %s }\n' "$declaration" > "$tmp/single.meh"
	if "$compiler" check "$tmp/single.meh" --stdlib "$root/stdlib" > "$tmp/rejected" 2>&1; then echo "accepted single-result fallible construction: $declaration" >&2; exit 1; fi
	grep -Fq 'new with a fallible init returns both the object and an error; assign them together' "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
done
while IFS='|' read -r construction diagnostic; do
	cat > "$tmp/arguments.meh" <<MEH
class Fallible { fn init(value:int64) error { ret nil } }
fn main() { _,_ = $construction }
MEH
	if "$compiler" check "$tmp/arguments.meh" --stdlib "$root/stdlib" > "$tmp/rejected" 2>&1; then echo "accepted invalid fallible construction: $construction" >&2; exit 1; fi
	grep -Fq "$diagnostic" "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
done <<'CASES'
new Fallible|expects 1 arguments, got 0
new Fallible(1,2)|expects 1 arguments, got 2
new Fallible("text")|requires int64, got string
new Fallible(missing)|unknown variable 'missing'
pool.new Fallible(1)|allocator pool 'pool' is not active
CASES
printf 'Class defaults: native/LLVM ownership, initializer policy, nullable fields, imported globals and script execution passed\n'
