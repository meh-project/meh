#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$(command -v mehc)}
stdlib=${2:-$root/stdlib}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-top-level.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "top_level_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v timeout || command -v gtimeout)

fail()
{
	echo "top_level_test: $*" >&2
	exit 1
}

cp -R "$root/tests/toolchain/fixtures/record_interface/records" "$tmp/records"
cat > "$tmp/imported.meh" <<'EOF'
@mod script_fixture
@inc ./records

fn scriptWorker(value:records.ImportedRecordProbe)
{
	if value.read() != 8 { exit(3) }
}
if true
{
	value = records.Make(7)
	if value.leaf.source.read() != 7 { exit(1) }
}
if records.ImportedRecordInterfaceDeaths != 1 { exit(2) }
if true { co scriptWorker(new records.ImportedRecordProbe(8)) }
if records.ImportedRecordInterfaceDeaths != 2 { exit(4) }
defer println("imported script ok")
EOF

cat > "$tmp/arguments.meh" <<'EOF'
@inc os

fn scriptProgramName() string { ret os.Progname() }
if scriptProgramName() != os.Progname() { exit(1) }
defer println("defer first")
defer println("defer second")
println("argv {} {}", argv[0], argv[1])
println("progname {}", os.Progname())
exit(7)
EOF
printf 'imported script ok\n' > "$tmp/imported.expected"

for backend in llvm darwin-arm64
do
	for fixture in imported arguments
	do
		MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
			"$timeout" -k 5 60 "$compiler" build "$tmp/$fixture.meh" --stdlib "$stdlib" \
			--static-runtime --static-stdlib -o "$tmp/$fixture-$backend" > "$tmp/build.log" 2>&1 || {
			cat "$tmp/build.log" >&2
			fail "$backend could not build $fixture"
		}
		set +e
		"$timeout" -k 2 10 "$tmp/$fixture-$backend" alpha beta > "$tmp/$fixture-$backend.stdout" 2> "$tmp/$fixture-$backend.stderr"
		rc=$?
		set -e
		printf '%s\n' "$rc" > "$tmp/$fixture-$backend.status"
		expected=0
		if [ "$fixture" = arguments ]; then expected=7; fi
		[ "$rc" -eq "$expected" ] || { cat "$tmp/$fixture-$backend.stderr" >&2; fail "$backend $fixture returned $rc"; }
		[ ! -s "$tmp/$fixture-$backend.stderr" ] || fail "$backend $fixture wrote unexpected stderr"
		case "$fixture" in
			imported) cmp "$tmp/imported.expected" "$tmp/$fixture-$backend.stdout" || fail "$backend imported script output differs" ;;
			arguments)
				printf 'argv alpha beta\nprogname %s\n' "$tmp/$fixture-$backend" > "$tmp/arguments.expected"
				cmp "$tmp/arguments.expected" "$tmp/$fixture-$backend.stdout" || {
					cat "$tmp/$fixture-$backend.stdout" >&2
					fail "$backend script arguments or defers differ"
				}
				# Only argv[0], exposed by Progname, differs between the binaries.
				sed '/^progname /d' "$tmp/$fixture-$backend.stdout" > "$tmp/$fixture-$backend.normalised"
				;;
		esac
	done
done
for fixture in imported arguments
do
	for suffix in stderr status
	do
		cmp "$tmp/$fixture-llvm.$suffix" "$tmp/$fixture-darwin-arm64.$suffix" || fail "$fixture $suffix differs between backends"
	done
	output=stdout
	if [ "$fixture" = arguments ]; then output=normalised; fi
	cmp "$tmp/$fixture-llvm.$output" "$tmp/$fixture-darwin-arm64.$output" || fail "$fixture stdout differs between backends"
done

mkdir -p "$tmp/module-globals/helper"
cat > "$tmp/module-globals/main.meh" <<'EOF'
@mod script_module_main
@inc ./helper
mut Count:int64
class Probe {}
extend class Probe
{
	fn SetCount(value:int64) { Count = value }
}
fn readCount() int64 { ret Count }
Count = 37
if readCount() != 37 { exit(1) }
probe = new Probe
probe.SetCount(39)
println(readCount())
EOF
printf '@mod imported_helper\nfn Helper() int64 { ret 1 }\n' > "$tmp/module-globals/helper/helper.meh"
printf '39\n' > "$tmp/module-globals.expected"
for backend in llvm darwin-arm64
do
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-module-global-cache" \
		"$timeout" -k 5 60 "$compiler" build "$tmp/module-globals/main.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib -o "$tmp/module-globals-$backend" > "$tmp/module-globals-build.log" 2>&1 || {
		cat "$tmp/module-globals-build.log" >&2
		fail "$backend could not build named-module top-level global probe"
	}
	"$timeout" -k 2 10 "$tmp/module-globals-$backend" > "$tmp/module-globals-$backend.stdout" 2> "$tmp/module-globals-$backend.stderr" || {
		cat "$tmp/module-globals-$backend.stderr" >&2
		fail "$backend named-module top-level global probe failed"
	}
	cmp "$tmp/module-globals.expected" "$tmp/module-globals-$backend.stdout" || fail "$backend named-module global value differs"
	[ ! -s "$tmp/module-globals-$backend.stderr" ] || fail "$backend named-module probe wrote unexpected stderr"
done
echo 'top_level_test: ok'
