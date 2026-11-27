#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_stack_prepare_test.sh COMPILER [STDLIB] [all|owned|globals]}
stdlib=${2:-$root/stdlib}
variant=${3:-all}
case "$variant" in all) modes='scalar raw wrapper owned globals';; owned) modes=owned;; globals) modes=globals;; *) printf 'Unknown preparation variant: %s\n' "$variant" >&2; exit 2;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-stack-prepare.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"
	else printf 'Stack-preparation artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_stack_prepare"
mkdir "$work/compiler" "$work/wrapper" "$work/deny"
cp "$root"/mehc/*.meh "$work/compiler/"
cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/compiler/"
cp "$root/tests/toolchain/fixtures/amd64_runtime_policy/driver.meh" "$work/compiler/main.meh"
: > "$work/compiler/mehkfile"
run env MEH_CACHE_DIR="$work/compiler-cache" "$compiler" build "$work/compiler/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/driver"
cp -R "$stdlib" "$work/stdlib"
rm -rf "$work/stdlib/runtime"; mkdir "$work/stdlib/runtime"
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
cp "$stdlib/runtime/coro_memory_reserve.meh" "$stdlib/runtime/coro_memory_linux_x86_64.meh" \
	"$stdlib/runtime/syscall.meh" "$stdlib/runtime/native_amd64_contracts.meh" "$work/stdlib/runtime/"
run ruby -e 's=File.read(ARGV[0]); declaration=s[/^extern fn meh_current_fp\(\) uint64$/] or abort "missing current-frame ABI"; File.write(ARGV[1],"@mod runtime\n"+declaration+"\n")' "$stdlib/runtime/current_frame.meh" "$work/stdlib/runtime/frame_abi.meh"
run ruby -e 's=File.read(ARGV[0]); query=s[/^fn MehRuntimeAmd64CallbackFrames\(\) uint64 \{[^\n]+\}$/] or abort "missing callback query"; File.write(ARGV[1],"@mod runtime\n"+query+"\n")' "$stdlib/runtime/rc.meh" "$work/stdlib/runtime/callback_contract.meh"
printf '@mod runtime\n@inc runtime\nfn WrapperAnchor() int64 { ret 3 }\n' > "$work/wrapper/main.meh"
: > "$work/wrapper/mehkfile"
awk '/^\.text$/ { exit } { print }' "$stdlib/runtime/asm/context_linux_x86_64.s" > "$work/support.s"
for symbol in meh_tls_alt_stack_get meh_tls_alt_stack_set meh_tls_stack_limit_get meh_tls_stack_limit_set meh_stack_limit meh_tls_coro_get meh_current_sp meh_current_fp meh_stack_prepare meh_stack_growth_handler; do
	awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
done
cat "$stdlib/runtime/asm/syscall_linux_x86_64.s" >> "$work/support.s"
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() {
	env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="${pipeline:-legacy}" "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/runtime.o" full 0 native
}
execute() {
	if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$work/combined.o" "$work/caller.c"
	else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$work/caller.c" "$work/combined.o" -o "$work/check" && "$work/check"; fi
}
provider_object=''; support_object="$work/support.o"
combine() { run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$1" "$support_object" $provider_object -o "$work/combined.o"; }
for mode in $modes; do
	source="$fixture/runtime.meh"; if [ "$mode" = wrapper ] || [ "$mode" = owned ] || [ "$mode" = globals ]; then source="$fixture/wrapper.meh"; fi
	cp "$source" "$work/stdlib/runtime/runtime.meh"
	: > "$work/caller.c"
	if [ "$mode" = raw ]; then cat "$fixture/raw.meh" >> "$work/stdlib/runtime/runtime.meh"; printf '#define RAW_PREPARE 1\n' > "$work/caller.c"; fi
	if [ "$mode" = wrapper ] || [ "$mode" = owned ] || [ "$mode" = globals ]; then
		printf '#define WRAPPER_PREPARE 1\n' > "$work/caller.c"
		run ruby -e 's=File.read(ARGV[0]); body=s[/^fn hashBytes\(.*?^}/m] or abort "missing byte hash"; File.open(ARGV[1],"a") {|f| f.puts body}' "$stdlib/runtime/maps.meh" "$work/stdlib/runtime/runtime.meh"
	fi
	cat "$fixture/caller.c" >> "$work/caller.c"
	if [ "$mode" = owned ] || [ "$mode" = globals ]; then
		run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing wrapped hash" unless s.sub!("fn hashBytes(","fn BootstrapHashBytesBody("); File.write(p,s+File.read(ARGV[1]))' "$work/stdlib/runtime/runtime.meh" "$fixture/owned.meh"
		if [ "$mode" = globals ]; then cat "$fixture/globals.meh" >> "$work/stdlib/runtime/runtime.meh"; printf "#define GLOBAL_PREPARE 1\n" > "$work/global-caller.c"; cat "$work/caller.c" >> "$work/global-caller.c"; mv "$work/global-caller.c" "$work/caller.c"; fi
		run ruby "$root/tests/toolchain/fixtures/morestack_migration/native_owned.rb" "$stdlib" "$work" false bootstrap
		run ruby -e 'p=ARGV[0]; s=File.read(p); %w[coroRootsPush coroRootsPop MehRuntimeAmd64CallbackFrames].each {|name| abort "missing owned bridge #{name}" unless s.sub!(".globl mehfn.#{name}\nmehfn.#{name}:\n jmp #{name=="MehRuntimeAmd64CallbackFrames" ? "provider.MehRuntimeAmd64CallbackFrames" : "rootabi.Root"+(name=="coroRootsPush" ? "Push" : "Pop")}\n", "")}; File.write(p,s)' "$work/bridges.s"
		cat "$work/support.s" "$work/bridges.s" "$stdlib/runtime/asm/callback_address_linux_x86_64.s" > "$work/owned-support.s"
		run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/owned-support.s" -o "$work/owned-support.o"
		support_object="$work/owned-support.o"
		printf '#define OWNED_PREPARE 1\n' > "$work/owned-caller.c"; cat "$work/caller.c" >> "$work/owned-caller.c"
		run ruby -e 's=File.read(ARGV[0]); abort "missing allocation owner" unless s.sub!(/^static struct allocations \*current_allocations\(void\) \{.*?^}/m,"static _Thread_local struct allocations bootstrap_allocations;\nstatic struct allocations *current_allocations(void) { return &bootstrap_allocations; }"); File.open(ARGV[1],"a") {|f| f.write(s)}' "$root/tests/toolchain/fixtures/amd64_context_switch/owned.c" "$work/owned-caller.c"
		cat "$fixture/owned.c" >> "$work/owned-caller.c"; mv "$work/owned-caller.c" "$work/caller.c"
	fi
	for pipeline in legacy local registers; do
		if [ "$mode" = owned ] || [ "$mode" = globals ]; then
			run env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/provider/main.meh" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$work/provider.o"
			provider_object="$work/provider.o"
		fi
		run native; combine "$work/runtime.o"; run execute
		printf 'PASS native stack preparation: %s %s at 2/4/10 threads and OOM\n' "$pipeline" "$mode"
	done
	if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
		if [ "$mode" = owned ] || [ "$mode" = globals ]; then
			run env MEH_BACKEND=llvm "$work/driver" "$work/provider/main.meh" "$work/stdlib" "$work/provider.ll" full 0 llvm-provider
		fi
		run env MEH_BACKEND=llvm "$work/driver" "$work/wrapper/main.meh" "$work/stdlib" "$work/control.ll" full 0 llvm
		# The stationary-host root providers are supplied by the C control.
		run ruby -e 's=File.read(ARGV[0]).gsub(/^define internal (?=[^\n]*@mehfn\.)/,"define "); s+="\ndeclare void @mehfn.coroRootsPush(i64)\ndeclare void @mehfn.coroRootsPop()\n"; File.write(ARGV[1],s)' "$work/control.ll" "$work/public.ll"
		if [ "$mode" = owned ] || [ "$mode" = globals ]; then
			# This extracted runtime places its managed providers in another
			# object. Declare the helper call types used by production IrGen.
			cat > "$work/owned-declarations.ll" <<'OWNED_DECLARATIONS'
declare i64 @mehfn.classAlloc(i64)
declare void @mehfn.retain(i64)
declare void @mehfn.release(i64,i64)
declare ptr @mehfn.listNew(i64,i64)
declare void @mehfn.listGrow(i64,i64)
declare void @mehfn.listRetain(i64)
declare void @mehfn.listRelease(i64,i64)
declare void @mehfn.strRetain(i64)
declare void @mehfn.strRelease(i64)
declare ptr @mehfn.strConcat(i64,i64)
declare i32 @mehfn.strCmp(i64,i64)
declare i64 @mehfn.runtimeRawAlloc(i64)
declare void @mehfn.runtimeRawFree(i64)
declare void @mehfn.weakNil(i64)
declare void @mehfn.nilDeref(i64,i64)
declare void @mehfn.listBounds(i64,i64)
declare i64 @mehfn.beginOwnedTeardown(i64,i64)
declare void @mehfn.endOwnedTeardown(i64)
declare ptr @mehfn.bytesNew(i64)
declare void @mehfn.bytesGrow(i64,i64)
declare void @mehfn.bytesAppend(i64,i64)
declare void @mehfn.bytesRelease(i64)
OWNED_DECLARATIONS
			cat "$work/owned-declarations.ll" >> "$work/public.ll"
			cat "$work/owned-declarations.ll" >> "$work/provider.ll"
		fi
		for level in 0 2; do
			passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
			run "$AMD64_RAW_OPT" "--passes=$passes" "$work/public.ll" -o "$work/control.bc"
			run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/control.bc" -o "$work/control.o"
			if [ "$mode" = owned ] || [ "$mode" = globals ]; then
				run "$AMD64_RAW_OPT" "--passes=$passes" "$work/provider.ll" -o "$work/provider.bc"
				run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/provider.bc" -o "$work/provider-llvm.o"
				provider_object="$work/provider-llvm.o"
			fi
			combine "$work/control.o"; run execute
			printf 'PASS LLVM stack preparation: O%s %s at 2/4/10 threads and OOM\n' "$level" "$mode"
		done
	fi
done
if [ "$mode" = owned ] || [ "$mode" = globals ]; then provider_object="$work/provider.o"; fi
cp "$work/caller.c" "$work/positive-caller.c"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing bootstrap query" unless s.sub!("ret 1536","budget:uint64=1536; ret budget"); File.write(p,s)' "$work/stdlib/runtime/native_amd64_contracts.meh"
run native; combine "$work/runtime.o"; run execute
for declaration in 'fn MehRuntimeAmd64BootstrapFrames() int64 { ret 1536 }' 'fn MehRuntimeAmd64BootstrapFrames() uint64 { budget:uint64=1536; other:uint64=0; ret budget+other }'; do
	printf '@mod runtime\n%s\n' "$declaration" > "$work/stdlib/runtime/native_amd64_contracts.meh"
	printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
	if native > "$work/rejected.log" 2>&1; then cat "$work/rejected.log"; exit 1; fi
	grep -F 'bootstrap-frame query requires a bounded non-calling uint64() runtime entry' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
	cmp "$work/expected" "$work/runtime.o"
done
cp "$stdlib/runtime/native_amd64_contracts.meh" "$work/stdlib/runtime/native_amd64_contracts.meh"
cp "$work/stdlib/runtime/runtime.meh" "$work/saved-runtime.meh"
cp "$work/wrapper/main.meh" "$work/saved-wrapper.meh"
for abi in result source; do
	cp "$work/saved-runtime.meh" "$work/stdlib/runtime/runtime.meh"
	cp "$work/saved-wrapper.meh" "$work/wrapper/main.meh"
	if [ "$abi" = result ]; then
		run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing stack preparation ABI" unless s.sub!("extern fn meh_stack_prepare()","extern fn meh_stack_prepare() uint64"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
	else
		run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing stack preparation ABI" unless s.sub!("extern fn meh_stack_prepare()",""); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
		printf '\nextern fn meh_stack_prepare()\n' >> "$work/wrapper/main.meh"
	fi
	printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
	if native > "$work/rejected.log" 2>&1; then cat "$work/rejected.log"; exit 1; fi
	grep -F 'stack preparation requires the trusted void() runtime ABI' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
	cmp "$work/expected" "$work/runtime.o"
done
cp "$work/saved-runtime.meh" "$work/stdlib/runtime/runtime.meh"
cp "$work/saved-wrapper.meh" "$work/wrapper/main.meh"
cp "$fixture/unsupported_record.meh" "$work/stdlib/runtime/unsupported_record.meh"
printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
if native > "$work/rejected.log" 2>&1; then cat "$work/rejected.log"; exit 1; fi
grep -F 'stack preparation requires supported frame roots' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
cmp "$work/expected" "$work/runtime.o"
rm "$work/stdlib/runtime/unsupported_record.meh"
if [ "$mode" = owned ] || [ "$mode" = globals ]; then
	# Generated growth calls must not legitimise a mismatched or untrusted
	# source declaration sharing their assembly symbol.
	for contract in result narrow source; do
		cp "$work/saved-runtime.meh" "$work/stdlib/runtime/runtime.meh"
		cp "$work/saved-wrapper.meh" "$work/wrapper/main.meh"
		case "$contract" in
		 result) printf '\nextern fn meh_morestack(request:uint64) uint64\n' >> "$work/stdlib/runtime/runtime.meh";;
		 narrow) printf '\nextern fn meh_morestack(request:uint32)\n' >> "$work/stdlib/runtime/runtime.meh";;
		 source) printf '\nextern fn meh_morestack(request:uint64)\n' >> "$work/wrapper/main.meh";;
		esac
		printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
		if native > "$work/rejected.log" 2>&1; then printf 'Unverified growth declaration accepted\n' >&2; exit 1; fi
		grep -F 'unsupported callback meh_morestack' "$work/rejected.log" >/dev/null || { cat "$work/rejected.log"; exit 1; }
		cmp "$work/expected" "$work/runtime.o"
	done
	cp "$work/saved-runtime.meh" "$work/stdlib/runtime/runtime.meh"
	cp "$work/saved-wrapper.meh" "$work/wrapper/main.meh"
fi
if [ "$mode" = globals ]; then
	printf '\nstruct UnsupportedGlobalRecord { value:int64 }\nmut unsupportedOwnedGlobal:UnsupportedGlobalRecord\n' >> "$work/stdlib/runtime/runtime.meh"
	printf 'preserve output\n' > "$work/runtime.o"; cp "$work/runtime.o" "$work/expected"
	if native > "$work/rejected.log" 2>&1; then printf 'Unverified global representation accepted\n' >&2; exit 1; fi
	grep -F 'module global requires int64, uint64, bool, float32, float64 or a supported hosted managed handle' "$work/rejected.log" >/dev/null || { cat "$work/rejected.log"; exit 1; }
	cmp "$work/expected" "$work/runtime.o"
	cp "$work/saved-runtime.meh" "$work/stdlib/runtime/runtime.meh"
fi
printf '#define OMIT_OOM 1\n' > "$work/caller.c"; cat "$work/positive-caller.c" >> "$work/caller.c"
for contract in missing incompatible; do
	cp "$stdlib/runtime/native_amd64_contracts.meh" "$work/stdlib/runtime/native_amd64_contracts.meh"
	if [ "$contract" = missing ]; then rm "$work/stdlib/runtime/native_amd64_contracts.meh"
	else run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing bootstrap budget" unless s.sub!("ret 1536","ret 0"); File.write(p,s)' "$work/stdlib/runtime/native_amd64_contracts.meh"; fi
	run native; combine "$work/runtime.o"
	rc=0; execute > "$work/rejected.log" 2>&1 || rc=$?
	if [ "$contract" = missing ]; then
		[ "$rc" = 1 ] && grep -F 'undefined reference to' "$work/rejected.log" > /dev/null && grep -F 'mehfn.MehRuntimeAmd64BootstrapFrames' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
	else [ "$rc" = 132 ] || { cat "$work/rejected.log"; exit 1; }; fi
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log"; exit 1; }
