#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: mld_driver_integration_test.sh COMPILER FROZEN_STDLIB FRESH_MLD [CACHE_DIR] [FULL_PROVIDER_DIR] [RECEIPT_DIR]}
stdlib=${2:?frozen stdlib required}
real_mld=${3:?fresh mld required}
cache=${4:-}
providers=${5:-}
receipts=${6:-}
for path in "$compiler" "$stdlib" "$real_mld"; do case "$path" in /*) ;; *) echo 'absolute input paths required' >&2; exit 1 ;; esac; done
[ -x "$compiler" ] && [ -x "$real_mld" ] || exit 1
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}"/meh-mld-integration.XXXXXX)
cleanup()
{
	status=$?
	if [ -n "$receipts" ]; then
		mkdir -p "$receipts"
		for file in "$tmp"/*.log "$tmp"/*.stdout "$tmp"/*.stderr "$tmp"/*.dependencies "$tmp"/*.argv "$tmp"/*.sha256 "$tmp"/full-runtime.path; do
			[ ! -f "$file" ] || cp "$file" "$receipts/"
		done
	fi
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'MLD integration artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'mld_driver_integration_test: %s\n' "$*" >&2; exit 1; }
limit=$(command -v gtimeout || command -v timeout || true)
[ -n "$limit" ] || fail 'timeout command required'
mkdir "$tmp/bin" "$tmp/tool paths" "$tmp/program source" "$tmp/unsupported" "$tmp/output"
cp "$root/tests/toolchain/fixtures/mld_driver_integration/main.meh" "$tmp/program source/main.meh"
cp "$root/tests/toolchain/fixtures/mld_driver_integration/main.meh" "$tmp/unsupported/main.meh"
cp "$root/tests/toolchain/fixtures/mld_driver_integration/unsupported.mehkfile" "$tmp/unsupported/mehkfile"
ln -s "$real_mld" "$tmp/bin/mld"
[ -n "$cache" ] || cache="$tmp/cache"
export MEH_CACHE_DIR="$cache"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT MEHPROCS
unset DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH LD_LIBRARY_PATH LIBRARY_PATH
export MEH_MLD_INTEGRATION_REAL="$real_mld"
export MEH_MLD_INTEGRATION_CALLS="$tmp/wrapper-calls"
export MEH_MLD_INTEGRATION_ARGV="$tmp/wrapper-argv"
wrapper="$tmp/tool paths/compatible linker"
cat > "$wrapper" <<'WRAPPER'
#!/bin/sh
printf '%s\n' 'A' >> "$MEH_MLD_INTEGRATION_CALLS"
{
	printf '%s\n' 'invocation A'
	for argument do printf 'arg=%s\n' "$argument"; done
} >> "$MEH_MLD_INTEGRATION_ARGV"
exec "$MEH_MLD_INTEGRATION_REAL" "$@"
WRAPPER
chmod +x "$wrapper"
: > "$MEH_MLD_INTEGRATION_CALLS"
: > "$MEH_MLD_INTEGRATION_ARGV"
printf 'mld driver integration\n' > "$tmp/expected"
shasum -a 256 "$compiler" "$real_mld" > "$tmp/producers.sha256"

build_case()
{
	label=$1; backend=$2; selected=$3; output=$4; source=$5; mode=$6
	selection=; [ "$backend" = native ] || selection=llvm
	set -- "$compiler" build "$source" --stdlib "$stdlib" --runtime full --linker "$selected" --profile release --strip never --verbose -o "$output"
	if [ "$mode" = static ]; then set -- "$@" --static-runtime --static-stdlib; fi
	if [ "$mode" = dynamic ]; then set -- "$@" --static-stdlib; fi
	if [ "$mode" = dynamic ] && [ -n "$providers" ]; then
		if ! PATH="$tmp/bin:$PATH" LIBRARY_PATH="$providers" MEH_BACKEND="$selection" "$limit" -k 5 180 "$@" > "$tmp/$label.build.log" 2>&1; then cat "$tmp/$label.build.log" >&2; fail "$label build failed"; fi
	else
		if ! PATH="$tmp/bin:$PATH" MEH_BACKEND="$selection" "$limit" -k 5 180 "$@" > "$tmp/$label.build.log" 2>&1; then cat "$tmp/$label.build.log" >&2; fail "$label build failed"; fi
	fi
}
run_case()
{
	label=$1; output=$2
	MEHPROCS=8 MEH_LEAK=1 "$limit" -k 2 20 "$output" > "$tmp/$label.stdout" 2> "$tmp/$label.stderr" || { cat "$tmp/$label.stderr" >&2; fail "$label execution failed"; }
	cmp "$tmp/expected" "$tmp/$label.stdout" || fail "$label stdout differs"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$label.stderr" || { cat "$tmp/$label.stderr" >&2; fail "$label leaked"; }
	/usr/bin/otool -L "$output" > "$tmp/$label.dependencies"
	if grep -Fq 'libc++' "$tmp/$label.dependencies"; then cat "$tmp/$label.dependencies" >&2; fail "$label acquired an unwanted C++ dependency"; fi
}

# A native child proves the repaired producer policy, independent of how this
# compiler executable was linked by its previous bootstrap generation.
native_output="$tmp/output/native child"
build_case native native mld "$native_output" "$tmp/program source" static
run_case native "$native_output"
build_case warm native mld "$native_output" "$tmp/program source" static
grep -Fq 'up to date (cached)' "$tmp/warm.build.log" || fail 'warm native mld build did not report cache reuse'
rm "$native_output"

builtin_output="$tmp/output/builtin app"
build_case builtin llvm mld "$builtin_output" "$tmp/program source" static
run_case builtin "$builtin_output"
rm "$builtin_output"

explicit_output="$tmp/output/explicit app"
build_case explicit llvm "$real_mld" "$explicit_output" "$tmp/program source" static
run_case explicit "$explicit_output"
rm "$explicit_output"

wrapped_output="$tmp/output/wrapped app"
build_case wrapped llvm "$wrapper" "$wrapped_output" "$tmp/program source" static
run_case wrapped "$wrapped_output"
[ -s "$MEH_MLD_INTEGRATION_CALLS" ] || fail 'arbitrary-name wrapper was not selected'
grep -Fxq 'arg=-arch' "$MEH_MLD_INTEGRATION_ARGV" || fail 'wrapper missed native architecture token'
grep -Fxq 'arg=arm64' "$MEH_MLD_INTEGRATION_ARGV" || fail 'wrapper missed architecture operand'
grep -Fxq 'arg=-demangle' "$MEH_MLD_INTEGRATION_ARGV" || fail 'wrapper missed driver demangling option'
cp "$MEH_MLD_INTEGRATION_ARGV" "$tmp/wrapped.argv"
calls=$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")
build_case wrapper_repeat llvm "$wrapper" "$wrapped_output" "$tmp/program source" static
[ "$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")" -gt "$calls" ] || fail 'unattested shell wrapper reused cached output'
calls=$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")

# A shell wrapper is executed on every build. It must still be invoked after
# an equal-size, equal-mtime edit.
cp -p "$wrapper" "$tmp/wrapper-before"
sed -e "s/'A'/'B'/g" -e 's/invocation A/invocation B/g' "$tmp/wrapper-before" > "$wrapper"
chmod +x "$wrapper"
touch -r "$tmp/wrapper-before" "$wrapper"
[ "$(wc -c < "$wrapper")" -eq "$(wc -c < "$tmp/wrapper-before")" ] || fail 'wrapper size changed'
build_case changed llvm "$wrapper" "$wrapped_output" "$tmp/program source" static
[ "$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")" -gt "$calls" ] || fail 'changed wrapper reused stale artifact'
grep -Fxq B "$MEH_MLD_INTEGRATION_CALLS" || fail 'new wrapper generation was not invoked'
run_case changed "$wrapped_output"
rm "$wrapped_output"

# A real dynamic import selects the same classic representation for an explicit
# arbitrary-path linker, without suppressing an explicit chained-output request.
: > "$MEH_MLD_INTEGRATION_ARGV"
dynamic_output="$tmp/output/dynamic app"
build_case dynamic llvm "$wrapper" "$dynamic_output" "$tmp/program source" dynamic
provider_root=$cache
[ -z "$providers" ] || provider_root=$providers
find "$provider_root" -type f -name libmeh_runtime_full.dylib > "$tmp/full-runtime.path"
[ "$(wc -l < "$tmp/full-runtime.path")" -eq 1 ] || fail 'expected exactly one fresh Full runtime provider'
full_runtime=$(cat "$tmp/full-runtime.path")
/usr/bin/nm -gUj "$full_runtime" > "$tmp/full-runtime.exports.log"
grep -Fxq '_mehfn.MehRuntimeDiagnosticsFull' "$tmp/full-runtime.exports.log" || fail 'Full runtime marker missing'
/usr/bin/otool -D "$full_runtime" > "$tmp/full-runtime.install-id.log"
grep -Fxq '@rpath/libmeh_runtime_full.dylib' "$tmp/full-runtime.install-id.log" || fail 'Full runtime install ID differs'
shasum -a 256 "$full_runtime" > "$tmp/full-runtime.sha256"
run_case dynamic "$dynamic_output"
grep -Fxq 'arg=-no_fixup_chains' "$MEH_MLD_INTEGRATION_ARGV" || fail 'generic classic default missing'
if grep -Fxq 'arg=-fixup_chains' "$MEH_MLD_INTEGRATION_ARGV"; then fail 'unexpected generated chained-output request'; fi
rm "$dynamic_output"

expect_failure()
{
	label=$1; selected=$2; source=$3; needle=$4
	output="$tmp/output/$label preserved"
	printf 'preserve existing output\n' > "$output"
	status=0
	PATH="$tmp/bin:$PATH" MEH_BACKEND=llvm "$limit" -k 5 180 "$compiler" build "$source" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$selected" --profile release --strip never --force -o "$output" > "$tmp/$label.build.log" 2>&1 || status=$?
	[ "$status" = 1 ] || { cat "$tmp/$label.build.log" >&2; fail "$label did not reject with status1"; }
	grep -Fq -- "$needle" "$tmp/$label.build.log" || { cat "$tmp/$label.build.log" >&2; fail "$label lost selected-tool diagnostic"; }
	printf 'preserve existing output\n' > "$tmp/expected-preserved"
	cmp "$tmp/expected-preserved" "$output" || fail "$label replaced existing output after failure"
}
calls=$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")
expect_failure missing "$tmp/tool paths/missing selected tool" "$tmp/program source" 'missing or non-executable tool'
[ "$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")" -eq "$calls" ] || fail 'missing tool fell back to another linker'
expect_failure unsupported "$wrapper" "$tmp/unsupported" "unsupported Darwin linker option '-fixup_chains'"
[ "$(wc -l < "$MEH_MLD_INTEGRATION_CALLS")" -gt "$calls" ] || fail 'unsupported option never reached selected linker'
printf 'MLD driver integration: native no-C++, builtin/path/wrapper, warm/change identity, Full dynamic, and no-fallback failures passed\n'
