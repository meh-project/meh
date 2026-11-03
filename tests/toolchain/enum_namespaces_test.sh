#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: enum_namespaces_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-enum-namespaces.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"; else echo "enum namespace artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] && [ -x "$compiler" ] || exit 1
cp -R "$root/tests/toolchain/fixtures/enum_namespaces" "$tmp/project"
reject()
{
	status=0
	"$timeout" -k 2 30 "$compiler" check "$tmp/project/main.meh" --stdlib "$stdlib" > "$tmp/reject.log" 2>&1 || status=$?
	[ "$status" -eq 1 ] && grep -Fq "$1" "$tmp/reject.log" || {
		cat "$tmp/reject.log" >&2; echo "unexpected enum rejection status $status" >&2; exit 1
	}
}
while IFS='|' read -r message source; do
	printf '@inc ./left\n@inc ./right\n%b\n' "$source" > "$tmp/project/main.meh"
	reject "$message"
done <<'CASES'
has no entry 'RightOnly'|fn main() { println(left.State.RightOnly) }
has no entry 'LeftOnly'|fn main() { println(right.State.LeftOnly) }
cannot reference 'State' unqualified|fn main() { println(State.Same) }
cannot use private type 'left.hidden'|fn main() { println(left.hidden.Value) }
cannot use private type 'right.hidden'|fn main() { println(right.hidden.Value) }
cannot use private type 'right.hidden'|fn main() { value:right.hidden = 42 }
cannot use private type 'right.hidden'|@dot ./right\nfn main() { println(hidden.Value) }
cannot initialise 'value' as|struct Record { Same:int64 }\nfn main() { State = new Record; State.Same = 500; value:byte = State.Same }
ambiguous enum name 'State'|@dot ./left\n@dot ./right\nfn main() { println(State.Same) }
unknown variable 'missing'|fn choose(value:int64) int64 { match value { case 0: ret 0 default: ret missing } }\nfn main() {}
unknown variable 'missing'|fn pair() int64, error { ret 7, nil }\nfn choose() int64 { match pair() { OK(value): ret value Err(problem): ret missing } }\nfn main() {}
unknown variable 'missing'|fn choose(ch:chan[int64]) int64 { select { default: ret 0 case <-ch: ret missing } }\nfn main() {}
CASES
printf '@inc ./left\n@dot ./right\nfn main() { value:State = State.Same; println(value) }\n' > "$tmp/project/main.meh"
"$timeout" -k 2 30 "$compiler" script --stdlib "$stdlib" "$tmp/project/main.meh" > "$tmp/dot.out" 2> "$tmp/dot.err" || { cat "$tmp/dot.err" >&2; exit 1; }
printf '22\n' > "$tmp/dot.expected"
cmp "$tmp/dot.expected" "$tmp/dot.out"
printf 'enum namespaces ok\n' > "$tmp/expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	for fixture in control dot; do
		source="$root/tests/toolchain/fixtures/enum_namespaces"
		expected="$tmp/expected"
		if [ "$fixture" = dot ]; then source="$tmp/project"; expected="$tmp/dot.expected"; fi
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend" "$timeout" -k 5 90 "$compiler" build "$source" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force \
			-o "$tmp/$backend-$fixture" > "$tmp/$backend-$fixture.build.log" 2>&1 || { cat "$tmp/$backend-$fixture.build.log" >&2; exit 1; }
		MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/$backend-$fixture" > "$tmp/$backend-$fixture.out" 2> "$tmp/$backend-$fixture.err" || {
			cat "$tmp/$backend-$fixture.out" "$tmp/$backend-$fixture.err" >&2; exit 1
		}
		cmp "$expected" "$tmp/$backend-$fixture.out"
		cmp "$tmp/leaks" "$tmp/$backend-$fixture.err"
	done
done
cat > "$tmp/project/main.meh" <<'SCRIPT'
@inc ./left
@inc ./right
enum State { Same = 33 }
const Alias:int64 = left.State.Same
struct Record { Same:int64 }
fn main()
{
	if left.State.Same != 11 or right.State.Same != 22 or State.Same != 33 { exit(1) }
	if left.Local() != 11 or right.Local() != 22 or Alias != 11 { exit(2) }
	State = new Record
	State.Same = 500
	if State.Same != 500 { exit(3) }
	println("enum namespaces ok")
}
SCRIPT
"$timeout" -k 2 30 "$compiler" script --stdlib "$stdlib" "$tmp/project/main.meh" > "$tmp/script.out" 2> "$tmp/script.err" || { cat "$tmp/script.err" >&2; exit 1; }
cmp "$tmp/expected" "$tmp/script.out"
echo 'enum namespaces: visibility/member rejection and native/LLVM/interpreted scope controls pass with zero compiled leaks'
