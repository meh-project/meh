#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: run_output_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-run-output.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Run output artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
export MEH_LEAK=0
cat > "$tmp/main.meh" <<'MEH'
fn main() int64
{
	for arg = argv { println("ARG {}", arg) }
	ret 7
}
MEH
for backend in ''; do
	export MEH_BACKEND="$backend"
	work="$tmp/${backend:-native}"
	mkdir "$work"
	cp "$tmp/main.meh" "$work/main.meh"
	cd "$work"
	check_run() {
		expected=$1; shift
		status=0
		# Guard the combined build/run command; run has no timeout option.
		"$bound" -k 5 300 "$compiler" run "$@" --stdlib "$root/stdlib" --static-runtime --static-stdlib > stdout 2> stderr || status=$?
		[ "$status" = 7 ] || { cat stdout stderr >&2; printf 'run exited %s\n' "$status" >&2; exit 1; }
		printf 'ARG first\nARG two words\n' | cmp - stdout
		test -x "$expected"
	}
	check_run build/run/main main.meh first 'two words'
	printf keep > build/run/unrelated
	check_run build/run/main main.meh first 'two words'
	test "$(cat build/run/unrelated)" = keep
	ln -s main.meh alias.meh
	check_run build/run/alias alias.meh first 'two words'
	mkdir explicit
	cd explicit
	check_run ./app ../main.meh first 'two words' -o app
	test ! -e build
	status=0
	"$bound" -k 5 90 "$compiler" run ../main.meh --stdlib "$root/stdlib" --static-runtime --static-stdlib -o absent/app > stdout 2> stderr || status=$?
	[ "$status" = 1 ] && [ ! -s stdout ] && [ ! -e absent ] || { cat stdout stderr >&2; exit 1; }
	grep -Fq 'publishing build outputs failed' stderr || { cat stderr >&2; exit 1; }
	cd ..
	mkdir blocked
	cd blocked
	printf blocker > build
	status=0
	"$bound" -k 5 30 "$compiler" run ../main.meh --stdlib "$root/stdlib" --static-runtime --static-stdlib > stdout 2> stderr || status=$?
	[ "$status" = 1 ] && [ ! -s stdout ] || { cat stdout stderr >&2; exit 1; }
	grep -Fq "error: could not create run output directory 'build/run':" stderr || { cat stderr >&2; exit 1; }
	test "$(cat build)" = blocker
	check_run ./app ../main.meh first 'two words' -o app
	cd ..
	mkdir project
	cp main.meh project/main.meh
	cat > project/mehkfile <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/run-output")
	b = p.Binary("app")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
	check_run project/app project app first 'two words'
	check_run project/app project --binary app first 'two words'
	status=0
	"$bound" -k 5 90 "$compiler" run --stdlib "$root/stdlib" --static-runtime --static-stdlib project -- --child 'two words' > stdout 2> stderr || status=$?
	[ "$status" = 7 ] && printf 'ARG --child\nARG two words\n' | cmp - stdout
	mkdir plain
	cp main.meh plain/main.meh
	printf 'fn helper() int64 { ret 1 }\n' > plain/zhelper.meh
	check_run main plain first 'two words'
	check_run main ./plain/ first 'two words'
	check_run main "$work/plain" first 'two words'
	check_run main "$work/plain/" first 'two words'
	check_run ./plain-app plain first 'two words' -o plain-app
	# A failed rebuild must never execute the previous successful output.
	printf 'fn broken(\n' > plain/zhelper.meh
	status=0
	"$bound" -k 5 90 "$compiler" run plain first 'two words' --stdlib "$root/stdlib" --static-runtime --static-stdlib > stdout 2> stderr || status=$?
	[ "$status" = 1 ] && [ ! -s stdout ] || { cat stdout stderr >&2; exit 1; }
	printf 'Run output: %s passed\n' "${backend:-native}"
done
