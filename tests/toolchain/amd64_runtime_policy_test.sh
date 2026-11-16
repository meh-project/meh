#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_runtime_policy_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-runtime-policy.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"
	else printf 'Runtime-policy artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_runtime_policy"
mkdir "$work/compiler" "$work/wrapper" "$work/deny"
cp "$root"/mehc/*.meh "$work/compiler/"
cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/compiler/"
cp "$fixture/driver.meh" "$work/compiler/main.meh"
: > "$work/compiler/mehkfile"
run env MEH_CACHE_DIR="$work/compiler-cache" "$compiler" build "$work/compiler/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/driver"
cp -R "$stdlib" "$work/stdlib"
rm -rf "$work/stdlib/runtime"
mkdir "$work/stdlib/runtime" "$work/stdlib/controls"
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
cp "$fixture/controls.meh" "$work/stdlib/controls/main.meh"
printf '@mod runtime\n@inc runtime\nfn WrapperAnchor() int64 { ret 3 }\n' > "$work/wrapper/main.meh"
: > "$work/wrapper/mehkfile"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
execute() {
	if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$work/caller.c"
	else run "${CC:-cc}" -std=c11 -Wall -Wextra -Werror "$work/caller.c" "$1" -o "$work/check"; run "$work/check"; fi
}
for mode in auto full; do
	diagnostics=0; if [ "$mode" = full ]; then diagnostics=1; fi
	# Auto scalar objects do not yet admit hosted globals. Check their policy
	# independently; exercise global initialisation and effects in full mode.
	if [ "$mode" = full ]; then cp "$fixture/hosted.meh" "$work/stdlib/runtime/hosted.meh"; fi
	if [ "$mode" = full ]; then
		run ruby -e 's=File.read(ARGV[0]); query=s[/^fn MehRuntimeAmd64CallbackFrames\(\) uint64 \{[^\n]+\}$/] or abort "missing callback-frame query"; File.open(ARGV[1],"a") {|f| f.puts query}' "$stdlib/runtime/rc.meh" "$work/stdlib/runtime/hosted.meh"
	fi
	for workers in 0 4; do
		printf '#define EXPECTED_DIAGNOSTICS %s\n#define EXPECTED_WORKERS %s\n' "$diagnostics" "$workers" > "$work/caller.c"
		margin=$(sed -n 's/^const stackCheckMargin:int64 = \([0-9][0-9]*\)$/\1/p' "$root/mehc/build_stackfeedback.meh")
		[ -n "$margin" ] || { printf 'Missing native callback margin\n' >&2; exit 1; }
		printf '#define EXPECTED_CALLBACK_MARGIN %s\n' "$margin" >> "$work/caller.c"
		cat "$fixture/caller.c" >> "$work/caller.c"
		for pipeline in legacy local registers; do
			run env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" "$mode" "$workers" native
			run "${AMD64_RAW_NM:-llvm-nm}" --undefined-only "$work/runtime.o"
			if grep -F unavailablePolicyCall "$work/command.log"; then exit 1; fi
			execute "$work/runtime.o"
			printf 'PASS runtime policy %s workers=%s: %s\n' "$mode" "$workers" "$pipeline"
		done
		if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
			cp "$work/caller.c" "$work/native-caller.c"
			printf '#define LLVM_POLICY_CONTROL 1\n' > "$work/caller.c"
			cat "$work/native-caller.c" >> "$work/caller.c"
			run env MEH_BACKEND=llvm "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/control.ll" "$mode" "$workers" llvm
			# The small runtime fixture supplies its nil-list providers in C.
			# Declare their production word ABIs for the extracted LLVM module.
			run ruby -e 's=File.read(ARGV[0]).gsub(/^define internal (?=[^\n]*@mehfn\.)/,"define "); s+="\ndeclare void @mehfn.listRetain(i64)\ndeclare void @mehfn.listRelease(i64, i64)\n"; File.write(ARGV[1],s)' "$work/control.ll" "$work/public.ll"
			for level in 0 2; do
				passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
				run "$AMD64_RAW_OPT" "--passes=$passes" "$work/public.ll" -o "$work/control.bc"
				run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/control.bc" -o "$work/control.o"
				execute "$work/control.o"
				printf 'PASS runtime policy %s workers=%s: LLVM O%s\n' "$mode" "$workers" "$level"
			done
		fi
	done
done
for query in signature call frame; do
	cp "$fixture/hosted.meh" "$work/stdlib/runtime/hosted.meh"
	run ruby -e 'kind=ARGV[0]; body="fn MehRuntimeAmd64CallbackFrames() int64 { ret 768 }"; if kind=="call"; body="extern fn contractProbe() uint64\nfn MehRuntimeAmd64CallbackFrames() uint64 { ret contractProbe() }"; elsif kind=="frame"; names=(0...96).map {|i| "home#{i}"}; body="fn MehRuntimeAmd64CallbackFrames() uint64 {\n"+names.each_with_index.map {|n,i| "#{n}=#{i}"}.join("\n")+"\nret uint64("+names.join("+")+"-4560)+768\n}"; end; File.open(ARGV[1],"a") {|f| f.puts body}' "$query" "$work/stdlib/runtime/hosted.meh"
	printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
	if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" full 0 native > "$work/rejected.log" 2>&1; then cat "$work/rejected.log"; exit 1; fi
	grep -F 'callback-frame query requires a bounded non-calling uint64() runtime entry' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
	cmp "$work/expected" "$work/runtime.o"
done
rm -f "$work/stdlib/runtime/hosted.meh"
# Zero workers and disabled instrumentation leave declared runtime defaults
# intact; they do not force those constants back to zero or false.
printf '@mod runtime\nconst coroFixedWorkerTotal:int64=9\nconst coroRaceEnabled:bool=true\nfn workerValue() int64 { ret coroFixedWorkerTotal }\nfn raceValue() bool { ret coroRaceEnabled }\n' > "$work/stdlib/runtime/runtime.meh"
printf '#include <stdint.h>\nextern int64_t workers(void) __asm__("mehfn.workerValue");\nextern _Bool race(void) __asm__("mehfn.raceValue");\nint main(void) { return workers()!=9 || !race(); }\n' > "$work/caller.c"
run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" full 0 native
execute "$work/runtime.o"
# A matching module and spelling outside the selected runtime confer no
# authority. This user declaration must keep its source value in full mode.
cp "$work/wrapper/main.meh" "$work/wrapper-saved.meh"
printf '@mod runtime\nconst runtimeDiagnosticsEnabled:bool=false\nfn WrapperAnchor() bool { ret runtimeDiagnosticsEnabled }\n' > "$work/wrapper/main.meh"
printf 'extern _Bool anchor(void) __asm__("mehfn.WrapperAnchor");\nint main(void) { return anchor() ? 1 : 0; }\n' > "$work/caller.c"
run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" full 4 native
execute "$work/runtime.o"
cp "$work/wrapper-saved.meh" "$work/wrapper/main.meh"
# Reject malformed trusted policy declarations before publishing an object.
for declaration in 'const runtimeDiagnosticsEnabled:int64=0' 'const coroFixedWorkerTotal:uint64=0'; do
	printf '@mod runtime\n%s\nfn policyProbe() int64 { ret 1 }\n' "$declaration" > "$work/stdlib/runtime/runtime.meh"
	printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
	if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" full 4 native > "$work/rejected.log" 2>&1; then cat "$work/rejected.log"; exit 1; fi
	grep -F 'native runtime policy constant has an incompatible analysed type' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
	cmp "$work/expected" "$work/runtime.o"
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log"; exit 1; }
