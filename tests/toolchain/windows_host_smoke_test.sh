#!/bin/sh
set -eu

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
	printf '%s\n' 'usage: windows_host_smoke_test.sh RUNNER MEHC.EXE [WINDOWS_STDLIB]' \
		'Use env for a native Windows POSIX shell, or pass a launcher for Windows executables.' \
		'The launcher must preserve the working directory, environment, arguments and exit status.' \
		'Pass the standard library path as seen by Windows if the compiler cannot discover it.' >&2
	exit 2
fi

runner=$(command -v "$1") || { printf 'Windows runner not found: %s\n' "$1" >&2; exit 2; }
compiler=$2
case "$runner" in /*|[A-Za-z]:*) ;; *) runner="$PWD/$runner" ;; esac
case "$compiler" in /*|[A-Za-z]:*) ;; *) compiler="$PWD/$compiler" ;; esac
[ -f "$compiler" ] || { printf 'Windows compiler not found: %s\n' "$compiler" >&2; exit 2; }

work=$(mktemp -d "${TMPDIR:-/tmp}/meh-windows-host-smoke.XXXXXX")
work=$(CDPATH= cd -- "$work" && pwd -P)
cleanup()
{
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"
	else printf 'Windows host smoke artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	printf 'Windows host smoke: %s\n' "$1" >&2
	exit 1
}

project="$work/projet café 雪"
mkdir -p "$project/asm"
cat > "$project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("tests/windows-host")
	app = p.Binary("probe")
	app.Source("main.meh")
	mehk.AddProject(p)
}
MEH
cat > "$project/main.meh" <<'MEH'
@inc os
@asm windows/amd64 "asm/marker.s"
extern fn windows_host_marker() int64

fn main() int64
{
	if len(argv) != 2 or argv[0] != "café 雪" or argv[1] != "quoted \"text\"" { ret 3 }
	data, e = os.Readfile("données 雪.txt")
	if e != nil or data != "fixture\n" or windows_host_marker() != 17 { ret 4 }
	println("Windows hosted smoke")
	ret 73
}
MEH
cat > "$project/asm/marker.s" <<'ASM'
.text
.globl windows_host_marker
windows_host_marker:
	movl $17, %eax
	retq
ASM
printf 'fixture\n' > "$project/données 雪.txt"

run_compiler()
{
	(cd "$project" && unset MEH_BACKEND MEH_RUNTIME MEH_RUNTIME_LIB &&
		MEH_CACHE_DIR=cache "$runner" "$compiler" "$@")
}

build()
{
	step=$1
	shift
	run_compiler build . --runtime full --static-runtime --static-stdlib "$@" > "$work/$step.log" 2>&1
}

run_fixture()
{
	code=0
	(cd "$project" && "$runner" "$project/probe.exe" 'café 雪' 'quoted "text"') > "$work/run.log" 2>&1 || code=$?
	[ "$code" = 73 ] || fail "fixture returned $code"
	grep -Fqx 'Windows hosted smoke' "$work/run.log" || fail 'fixture output was unexpected'
}

run_compiler version > "$work/version.log" 2>&1 || fail 'compiler did not start'
grep -Fq 'mehc v' "$work/version.log" || fail 'compiler version output was unexpected'
if [ "$#" -eq 3 ]; then set -- --stdlib "$3"; else set --; fi

build cold "$@" || fail 'cold build failed'
[ -s "$project/probe.exe" ] || fail 'default build did not emit a Windows executable'
[ -d "$project/cache" ] || fail 'compiler did not populate the private cache'
cp "$project/probe.exe" "$work/baseline.exe"
run_fixture

build warm "$@" || fail 'warm build failed'
grep -Fq 'probe.exe: up to date (cached)' "$work/warm.log" || fail 'warm build did not use the cache'
cmp "$work/baseline.exe" "$project/probe.exe" || fail 'warm build changed the executable'

rm "$project/probe.exe"
build restore "$@" || fail 'could not restore the executable from the cache'
grep -Fq 'probe.exe: up to date (cached)' "$work/restore.log" || fail 'restored executable was rebuilt'
cmp "$work/baseline.exe" "$project/probe.exe" || fail 'restored executable differs'

cat > "$project/main.meh" <<'MEH'
extern fn missing_windows_smoke_symbol() int64
fn main() int64 { ret missing_windows_smoke_symbol() }
MEH
if build failed "$@"; then fail 'invalid replacement linked successfully'; fi
grep -Eq 'undefined (or discarded )?symbol:? +missing_windows_smoke_symbol' "$work/failed.log" ||
	fail 'replacement failed before reaching the linker'
cmp "$work/baseline.exe" "$project/probe.exe" || fail 'failed link changed the existing executable'
run_fixture

printf 'ok Windows hosted compiler cold build, warm cache and failed-link rollback\n'
