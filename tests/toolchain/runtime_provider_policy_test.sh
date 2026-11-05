#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
runtime_abi=$(awk '/^const MehRuntimeABIVersion:int64 = / { print $NF }' "$root/mehc/compiler/abi.meh")
compiler=${1:?usage: runtime_provider_policy_test.sh COMPILER STDLIB}
stdlib=${2:?usage: runtime_provider_policy_test.sh COMPILER STDLIB}
# The compiler must embed its own RT/Std: controlled loader paths below are
# deliberately incompatible with a general compiler process.
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-provider-policy.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Provider policy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
fail() { cat "$tmp/build.log" "$tmp/stderr" 2>/dev/null >&2 || true; printf '%s\n' "$*" >&2; exit 1; }

# Apple as/ld construct independent assembly-only format controls. The compiler
# stamps real providers itself, so it cannot manufacture these contradictory
# markers. A wrong policy must fail before the argument hook (exit 87).
provider()
{
	stem=$1; destination=$2; policy=$3; marker=$4; dependency=${5:-}
	provider_abi=${6:-$runtime_abi}
	project="$tmp/project-$stem-$policy-$marker"
	mkdir -p "$project" "$destination"
	scope=mehfn; entry=MehRuntimeDiagnostics
	case "$stem" in meh_std*) scope=meh_std; entry=MehStdDiagnostics ;; esac
	cat > "$project/provider.s" <<EOF
.text
.p2align 2
.globl _$scope.${entry}ABI$provider_abi
_$scope.${entry}ABI$provider_abi:
	mov x0, #$provider_abi
	ret
.globl _$scope.$entry
_$scope.$entry:
	mov x0, #$policy
	ret
EOF
	if [ "$marker" != missing ]; then
		cat >> "$project/provider.s" <<EOF
.globl _$scope.$entry$marker
_$scope.$entry$marker:
	mov x0, #$policy
	ret
EOF
	fi
	if [ "$scope" = mehfn ]; then
		cat >> "$project/provider.s" <<'EOF'
.globl _mehfn.MehRuntimeABI
.globl _mehfn.MehCompilerABI
_mehfn.MehRuntimeABI:
_mehfn.MehCompilerABI:
	movn x0, #0
	lsr x0, x0, #1
	ret
.globl _mehfn.WorkerCount
_mehfn.WorkerCount:
	mov x0, #8
	ret
.globl _mehfn.runtimeSetArgs
_mehfn.runtimeSetArgs:
EOF
		if [ "$policy" = 0 ]; then printf '\tret\n' >> "$project/provider.s"; else printf '\tmov x0, #87\n\tb _exit\n' >> "$project/provider.s"; fi
		cat >> "$project/provider.s" <<'EOF'
.globl _mehfn.runtimeSetEnvironment
_mehfn.runtimeSetEnvironment:
	ret
.globl _mehfn.runtimeAbort
_mehfn.runtimeAbort:
	mov x0, #86
	b _exit
EOF
	fi
	if ! MACOSX_DEPLOYMENT_TARGET=15.0 /usr/bin/as -arch arm64 -o "$project/provider.o" "$project/provider.s" > "$tmp/build.log" 2>&1; then fail "could not assemble controlled provider $stem/$policy/$marker"; fi
	set -- /usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -install_name "@rpath/lib$stem.dylib" -undefined dynamic_lookup -o "$destination/lib$stem.dylib" "$project/provider.o" -lSystem
	if [ -n "$dependency" ]; then set -- "$@" -needed_library "$dependency"; fi
	if ! "$@" > "$tmp/build.log" 2>&1; then fail "could not link controlled provider $stem/$policy/$marker"; fi
}

provider meh_runtime "$tmp/good" 0 Auto
provider meh_runtime "$tmp/wrong" 1 Auto
provider meh_runtime "$tmp/stale" 0 missing
provider meh_runtime "$tmp/oldabi" 0 Auto '' "$((runtime_abi - 1))"
provider meh_runtime_full "$tmp/full" 3 Full
mkdir "$tmp/mixed"
cp "$tmp/good/libmeh_runtime.dylib" "$tmp/mixed/"
provider meh_std "$tmp/mixed" 0 Auto "$tmp/full/libmeh_runtime_full.dylib"
cat > "$tmp/query.meh" <<'EOF'
@inc runtime
fn main() int64 { ret runtime.WorkerCount() }
EOF
for backend in ${MEH_PROVIDER_BACKENDS:-native llvm}; do
	MEH_BACKEND=; [ "$backend" != llvm ] || MEH_BACKEND=llvm
	export MEH_BACKEND
	backend_linker=mld; [ "$backend" != llvm ] || backend_linker=${MEH_TEST_LLVM_LINKER:-mld}
	if "$timeout" -k 5 90 "$compiler" build "$tmp/query.meh" --stdlib "$stdlib" --static-runtime --linker "$backend_linker" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'static runtime with shared standard library was accepted'; fi
	grep -q 'shared standard library requires a shared Meh runtime; add --static-stdlib' "$tmp/build.log" || fail 'duplicate runtime ownership guidance missing'
	[ ! -e "$tmp/program" ] || fail 'invalid runtime ownership published an executable'
	for state in good wrong; do
		if ! DYLD_LIBRARY_PATH="$tmp/$state" "$timeout" -k 5 90 "$compiler" build "$tmp/query.meh" --stdlib "$stdlib" --static-stdlib --linker "$backend_linker" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail "$backend/$state query build failed"; fi
		if DYLD_LIBRARY_PATH="$tmp/$state" "$timeout" -k 2 10 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then status=0; else status=$?; fi
		if [ "$state" = good ]; then
			[ "$status" = 8 ] && [ ! -s "$tmp/stderr" ] || fail 'compatible provider failed'
		else
			[ "$status" = 86 ] || fail 'wrong policy reached argument initialisation'
			grep -Fxq 'error: incompatible Meh diagnostic provider flavour' "$tmp/stderr" || fail 'policy mismatch diagnostic missing'
		fi
		rm "$tmp/program"
	done
	for state in stale mixed oldabi; do
		set -- --static-stdlib
		[ "$state" != mixed ] || set --
		if DYLD_LIBRARY_PATH="$tmp/$state" "$timeout" -k 5 90 "$compiler" build "$tmp/query.meh" --stdlib "$stdlib" "$@" --linker "$backend_linker" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail "$state provider was accepted"; fi
		grep -q 'incompatible Meh provider' "$tmp/build.log" || fail 'provider preflight diagnostic missing'
		if [ "$state" = stale ]; then grep -q 'missing auto diagnostic policy exports' "$tmp/build.log" || fail 'stale provider reason missing'; fi
		if [ "$state" = oldabi ]; then grep -q 'incompatible runtime ABI identity' "$tmp/build.log" || fail 'old runtime ABI reason missing'; fi
		if [ "$state" = mixed ]; then grep -q 'incompatible runtime dependency' "$tmp/build.log" || fail 'mixed runtime pair reason missing'; fi
		[ ! -e "$tmp/program" ] || fail 'rejected provider published an executable'
	done
	printf 'Runtime provider policy: %s capability/order/pair controls passed\n' "$backend"
done

mkdir "$tmp/bare" "$tmp/embedded" "$tmp/adapter"
for library in bare embedded adapter; do
	cat > "$tmp/$library/mehkfile" <<EOF
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/provider-policy/$library")
	lib = p.SharedLibrary("$library")
	lib.Source("main.meh")
	mehk.AddProject(p)
}
EOF
done
printf '@mod bare\nfn Identity(value:int64) int64 { ret value }\n' > "$tmp/bare/main.meh"
printf '@mod embedded\nfn Value() int64 { values = new([]int64); append(values, 1); free(values); ret 8 }\n' > "$tmp/embedded/main.meh"
for library in bare embedded; do
	if ! MEH_BACKEND= "$timeout" -k 5 120 "$compiler" build "$tmp/$library" --stdlib "$stdlib" --static-runtime --static-stdlib --linker mld --force > "$tmp/build.log" 2>&1; then fail "$library standalone library build failed"; fi
	"$compiler" lib abi "$tmp/$library/lib$library.dylib" > "$tmp/$library.json"
	grep -q '"runtimeDiagnostics":0' "$tmp/$library.json" || fail 'library diagnostic policy missing'
done
grep -q '"runtimeOwnership":"none"' "$tmp/bare.json" || fail 'bare primitive library acquired a runtime owner'
grep -q '"runtimeOwnership":"embedded"' "$tmp/embedded.json" || fail 'allocating library lost its embedded owner'
case " ${MEH_PROVIDER_BACKENDS:-native llvm} " in
	*' llvm '*)
		if ! MEH_BACKEND=llvm "$timeout" -k 5 120 "$compiler" build "$tmp/embedded" --stdlib "$stdlib" --static-runtime --static-stdlib --linker "${MEH_TEST_LLVM_LINKER:-mld}" --force -o "$tmp/embedded/libembedded-llvm.dylib" > "$tmp/build.log" 2>&1; then fail 'LLVM standalone library build failed'; fi
		"$compiler" lib abi "$tmp/embedded/libembedded-llvm.dylib" > "$tmp/embedded-llvm.json"
		grep -q '"runtimeOwnership":"embedded"' "$tmp/embedded-llvm.json" || fail 'LLVM static runtime archive was advertised as an external owner'
		;;
esac
cat > "$tmp/bare-consumer.meh" <<EOF
@dynlib "$tmp/bare/libbare.dylib"
extern fn Identity(value:int64) int64
fn main() int64 { ret Identity(8) }
EOF
cat > "$tmp/embedded-consumer.meh" <<EOF
@dynlib "$tmp/embedded/libembedded.dylib"
extern fn Value() int64
fn main() int64 { ret Value() }
EOF
for backend in ${MEH_PROVIDER_BACKENDS:-native llvm}; do
	MEH_BACKEND=; [ "$backend" != llvm ] || MEH_BACKEND=llvm
	export MEH_BACKEND
	backend_linker=mld; [ "$backend" != llvm ] || backend_linker=${MEH_TEST_LLVM_LINKER:-mld}
	if ! "$timeout" -k 5 120 "$compiler" build "$tmp/bare-consumer.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$backend_linker" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'bare library was rejected by a different diagnostic cohort'; fi
	if "$timeout" -k 2 10 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then status=0; else status=$?; fi
	[ "$status" = 8 ] && [ ! -s "$tmp/stderr" ] || fail 'bare library integration failed'
	rm "$tmp/program"
	if "$timeout" -k 5 120 "$compiler" build "$tmp/embedded-consumer.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --linker "$backend_linker" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'two embedded runtime owners were accepted'; fi
	grep -q 'cannot prove a single runtime owner' "$tmp/build.log" || fail 'embedded ownership diagnostic missing'
done

# A runtime-free adapter must retain its dependency's cohort in its own ABI,
# so a later consumer cannot hide the conflicting runtime behind that adapter.
cat > "$tmp/adapter/main.meh" <<EOF
@mod adapter
@dynlib "$tmp/embedded/libembedded.dylib"
extern fn Value() int64
fn Forward() int64 { ret Value() }
EOF
if ! MEH_BACKEND= "$timeout" -k 5 120 "$compiler" build "$tmp/adapter" --stdlib "$stdlib" --static-runtime --static-stdlib --linker mld --force > "$tmp/build.log" 2>&1; then fail 'runtime-free adapter could not inherit its dependency owner'; fi
"$compiler" lib abi "$tmp/adapter/libadapter.dylib" > "$tmp/adapter.json"
grep -q '"runtimeOwnership":"embedded"' "$tmp/adapter.json" || fail 'adapter hid its transitive embedded owner'
cat > "$tmp/adapter-consumer.meh" <<EOF
@dynlib "$tmp/adapter/libadapter.dylib"
extern fn Forward() int64
fn main() int64 { ret Forward() }
EOF
if MEH_BACKEND= "$timeout" -k 5 120 "$compiler" build "$tmp/adapter-consumer.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker mld --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'adapter hid an incompatible diagnostic cohort'; fi
grep -q 'incompatible diagnostic cohort' "$tmp/build.log" || fail 'transitive diagnostic cohort mismatch was not reported'

# Legacy metadata stays inspectable, but cannot silently assert a safe build
# cohort. Preserve section sizes while simulating an older descriptor.
perl -pi -e 's/"runtimeDiagnostics"/"xuntimeDiagnostics"/g; s/"runtimeOwnership"/"xuntimeOwnership"/g' "$tmp/embedded/libembedded.dylib"
if ! "$timeout" -k 2 30 "$compiler" check "$tmp/embedded-consumer.meh" --stdlib "$stdlib" > "$tmp/check.log" 2>&1; then fail 'legacy shared ABI became uninspectable'; fi
if MEH_BACKEND= "$timeout" -k 5 120 "$compiler" build "$tmp/embedded-consumer.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --linker mld --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'unknown library runtime ownership was accepted'; fi
grep -q 'unknown runtime ownership' "$tmp/build.log" || fail 'legacy library rebuild guidance missing'
printf 'Runtime provider policy: bare, embedded, transitive and legacy cohort controls passed\n'

# The ordinary compiler plan builds an auto pair for distribution. Use a tiny
# physical compiler-shaped project and a complete frozen source copy, then
# consume that pair through installed-library discovery from another tree.
if [ "${MEH_PROVIDER_AUTO_FACTORY:-1}" = 1 ]; then
	unset DYLD_LIBRARY_PATH LD_LIBRARY_PATH
	rm -rf "$tmp/cache"
	mkdir -p "$tmp/auto-plan/mehc"
	cp -R "$stdlib" "$tmp/auto-plan/stdlib"
	cp "$MEH_BENCH_ROOT/darwin-arm64/runtime-lifecycle.meh" "$tmp/auto-plan/mehc/main.meh"
	cat > "$tmp/auto-plan/mehc/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/provider-policy/auto")
	b = p.Binary("lifecycle")
	b.Source("main.meh")
	mehk.AddProject(p)
}
EOF
	if ! MEH_BACKEND= "$timeout" -k 5 240 "$compiler" build "$tmp/auto-plan/mehc" --stdlib "$tmp/auto-plan/stdlib" --runtime auto --strip never --linker mld --force -o "$tmp/auto-plan/lifecycle" > "$tmp/build.log" 2>&1; then fail 'auto distribution pair build failed'; fi
	pair="$tmp/auto-plan/mehc/darwin-arm64/auto"
	for library in runtime std; do
		image="$pair/libmeh_$library.dylib"
		[ -f "$image" ] && [ -f "$tmp/auto-plan/libmeh_$library.dylib" ] || fail 'auto distribution filename missing'
		[ ! -e "$pair/libmeh_${library}_full.dylib" ] && [ ! -e "$pair/libmeh_${library}_leak.dylib" ] || fail 'auto distribution included optional diagnostic images'
		if nm "$image" | grep -Eq 'leak(Head|Enabled|Lock|IsEnabled|Enable|Report|Kind)|coroTrace(Emit|Enabled|EventCount)|coro(Arena|Slab|Pool|Exec|Park|Spawn)Stats|sched(Stats|Timing)|chanStats|memoryStats(Data|Add)|meh_profile_(install|disable)|profile(Samples|Count|Start)'; then fail 'auto provider retained diagnostic code or state'; fi
		if strings "$image" | grep -Eq 'MEH_(LEAK|PROFILE|CORO_TRACE|CORO_STATS|MEMORY_STATS)|meh (leak report|profiler|memory stats|coro stats)'; then fail 'auto provider retained diagnostic payload'; fi
		if otool -tvV "$image" | grep -Eq '[[:space:]](bl|callq?)[[:space:]].*(leakRegister|leakUnregister|memoryStatsAdd|coroTraceEmit)'; then fail 'auto provider retained diagnostic calls'; fi
	done
	if ! MEHPROCS=1 MEH_LIFECYCLE=available MEH_LEAK=1 MEH_MEMORY_STATS=1 MEH_CORO_STATS=1 MEH_PROFILE_OUTPUT="$tmp/profile" MEH_CORO_TRACE_OUTPUT="$tmp/trace" "$timeout" -k 2 15 "$tmp/auto-plan/lifecycle" alpha beta > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'auto distribution lifecycle failed'; fi
	grep -Fxq 'runtime lifecycle ok' "$tmp/stdout" || fail 'auto distribution lifecycle output missing'
	[ ! -s "$tmp/stderr" ] && [ ! -e "$tmp/profile" ] && [ ! -e "$tmp/trace" ] || fail 'auto distribution activated telemetry'
	if ! MEH_BACKEND= DYLD_LIBRARY_PATH="$pair" "$timeout" -k 5 120 "$compiler" build "$MEH_BENCH_ROOT/darwin-arm64/runtime-lifecycle.meh" --stdlib "$stdlib" --runtime auto --linker mld --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'real installed auto pair was rejected'; fi
	if ! DYLD_LIBRARY_PATH="$pair" MEHPROCS=1 MEH_LIFECYCLE=available MEH_LEAK=1 MEH_MEMORY_STATS=1 MEH_CORO_STATS=1 MEH_PROFILE_OUTPUT="$tmp/profile" MEH_CORO_TRACE_OUTPUT="$tmp/trace" "$timeout" -k 2 15 "$tmp/program" alpha beta > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'real installed auto pair lifecycle failed'; fi
	grep -Fxq 'runtime lifecycle ok' "$tmp/stdout" || fail 'installed auto pair lifecycle output missing'
	[ ! -s "$tmp/stderr" ] && [ ! -e "$tmp/profile" ] && [ ! -e "$tmp/trace" ] || fail 'installed auto pair activated telemetry'
	rm "$tmp/program"
	if ! MEH_BACKEND= DYLD_LIBRARY_PATH="$pair" "$timeout" -k 5 120 "$compiler" build "$tmp/query.meh" --stdlib "$stdlib" --runtime auto --static-stdlib --linker mld --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then fail 'shared worker-count query build failed'; fi
	if DYLD_LIBRARY_PATH="$pair" MEHPROCS=8 "$timeout" -k 2 10 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"; then status=0; else status=$?; fi
	[ "$status" = 8 ] && [ ! -s "$tmp/stdout" ] && [ ! -s "$tmp/stderr" ] || fail 'shared WorkerCount did not honour MEHPROCS=8'
	rm -rf "$tmp/auto-plan" "$tmp/cache"
	rm "$tmp/program"
	printf 'Runtime provider policy: generated and installed auto pair passed\n'
fi

# Real opt-in providers must be generated in the user cache, including a
# standard library whose dependency points to the same runtime flavour.
if [ "${MEH_PROVIDER_ON_DEMAND:-1}" = 1 ]; then
	unset DYLD_LIBRARY_PATH LD_LIBRARY_PATH
	cp "$root/tests/toolchain/fixtures/runtime_diagnostic_policy.meh" "$tmp/leak.meh"
	for mode in full leak; do
		rm -rf "$tmp/cache"
		set -- --leakcheck
		if [ "$mode" = full ]; then set -- "$@" --runtime full; fi
		if ! MEH_BACKEND= MEHPROCS=1 MEH_LIFECYCLE=available "$timeout" -k 5 240 "$compiler" run "$MEH_BENCH_ROOT/darwin-arm64/runtime-lifecycle.meh" --stdlib "$stdlib" "$@" --quiet --linker mld --force -o "$tmp/program" alpha beta > "$tmp/stdout" 2> "$tmp/stderr"; then fail "$mode on-demand pair build/run failed"; fi
		grep -Fxq 'runtime lifecycle ok' "$tmp/stdout" || fail 'generated pair did not execute the lifecycle control'
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr" || fail 'generated pair cleanup leaked'
		for library in runtime std; do
			rg --files "$tmp/cache/diagnostic-providers" | grep -q "/libmeh_${library}_${mode}\.dylib$" || fail 'opt-in provider was not generated in the user cache'
		done
		if ! MEH_BACKEND= "$timeout" -k 5 240 "$compiler" run "$tmp/leak.meh" --stdlib "$stdlib" "$@" --quiet --linker mld --force -o "$tmp/leak-program" leak > "$tmp/stdout" 2> "$tmp/stderr"; then fail "$mode provider negative leak build/run failed"; fi
		grep -Eq '^meh leak report: [1-9][0-9]* object\(s\) never freed' "$tmp/stderr" || fail 'generated provider silently disabled requested tracking'
		if ! env -u MEH_LEAK "$timeout" -k 2 15 "$tmp/leak-program" leak > "$tmp/stdout" 2> "$tmp/stderr"; then fail 'generated provider direct leak control failed'; fi
		grep -Eq '^meh leak report: [1-9][0-9]* object\(s\) never freed' "$tmp/stderr" || fail 'generated provider tracking depended on MEH_LEAK'
		rm "$tmp/program"
		rm "$tmp/leak-program"
		printf 'Runtime provider policy: generated matching %s pair passed\n' "$mode"
	done
fi
