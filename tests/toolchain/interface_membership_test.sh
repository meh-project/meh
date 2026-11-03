#!/bin/sh
# Cross emitting images and both object backends; no shared-library source
# registry or interface ordering is shared between provider and consumer.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
case $(uname -s):$(uname -m) in Darwin:arm64) ;; *) exit 0 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-membership.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else echo "interface membership artefacts: $work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run()
{
	log=$1
	shift
	if ! "$@" > "$log" 2>&1; then cat "$log" >&2; exit 1; fi
}
export CC="$work/no-c-compiler" CXX="$work/no-cxx-compiler"
export MEH_CACHE_DIR="$work/cache"
mkdir -p "$work/host/mehc"
ln -s "$root/stdlib" "$work/host/stdlib"
cat > "$work/host/mehc/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.invalid/membership-runtime")
	b = p.Binary("probe")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
printf 'fn main() {}\n' > "$work/host/mehc/main.meh"
run "$work/runtime.log" env MEH_BACKEND= "$compiler" build "$work/host/mehc" --stdlib "$root/stdlib" --static-stdlib --runtime full
export DYLD_LIBRARY_PATH="$work/host/mehc"
fixture="$root/tests/toolchain/fixtures/interface_membership"
for provider in native llvm; do
	selection=
	[ "$provider" != llvm ] || selection=llvm
	dir="$work/$provider"
	mkdir "$dir"
	cp "$fixture/provider.meh" "$dir/provider.meh"
	cat > "$dir/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.invalid/membership-provider")
	b = p.SharedLibrary("membership")
	b.Source("provider.meh")
	mehk.AddProject(p)
}
MEH
	run "$dir/provider.log" env MEH_BACKEND="$selection" "$compiler" build "$dir" --stdlib "$root/stdlib" --shared-runtime external --static-stdlib --runtime full
	mkdir "$dir/client"
	{
		printf '@dynlib "%s/libmembership.dylib"\n' "$dir"
		cat "$fixture/consumer.meh"
		for index in $(seq 0 69); do printf 'interface Missing%02d { fn Absent() int64 }\n' "$index"; done
		printf 'fn checkMissing(view:View)\n{\n'
		for index in $(seq 0 69); do printf ' if view has Missing%02d { eprintln("false Missing%02d"); exit(15) }\n' "$index" "$index"; done
		printf '}\n'
	} > "$dir/client/main.meh"
	for consumer in native llvm; do
		selection=
		[ "$consumer" != llvm ] || selection=llvm
		output="$dir/client/$consumer"
		run "$output.build.log" env MEH_BACKEND="$selection" "$compiler" build "$dir/client/main.meh" --stdlib "$root/stdlib" --shared-runtime external --static-stdlib --runtime full -o "$output"
		run "$output.run.log" env MEH_LEAK=1 perl -e 'alarm 15; exec @ARGV' "$output"
		grep -qx 'interface membership ok' "$output.run.log"
		grep -q '^meh leak report: 0 object(s) never freed' "$output.run.log"
		echo "interface membership: $provider provider / $consumer consumer passed"
	done
done
