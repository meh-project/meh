#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
variant=${3:-scalar}
case "$variant" in scalar|owned|borrowed|borrowed-errors) ;; *) printf 'Unknown context variant: %s\n' "$variant" >&2; exit 2;; esac
fixture="$root/tests/toolchain/fixtures/amd64_context_switch"
frames="$root/tests/toolchain/fixtures/morestack_migration"
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-context-switch.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
	else printf 'Context-switch artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir "$work/source" "$work/deny"
: > "$work/mehkfile"
cp "$fixture/main.meh" "$work/source/main.meh"
cp -R "$stdlib" "$work/stdlib"
rm -rf "$work/stdlib/runtime"; mkdir "$work/stdlib/runtime"
run ruby "$fixture/prepare.rb" "$stdlib" "$fixture" "$work" "$variant"
run ruby "$frames/native_roots.rb" "$stdlib" "$work" resume
provider_object=''
if [ "$variant" != scalar ]; then
	extension=concat; case "$variant" in borrowed*) extension=borrowed;; esac
	run ruby "$frames/native_owned.rb" "$stdlib" "$work" false "$extension"
	run ruby -e 'p=ARGV[0]; s=File.read(p); %w[coroRootsPush coroRootsPop].each {|name| s.sub!(".globl mehfn.#{name}\nmehfn.#{name}:\n jmp rootabi.Root#{name=="coroRootsPush" ? "Push" : "Pop"}\n", "")}; File.write(p,s)' "$work/bridges.s"
	cat "$work/root_layout.h" "$work/owned-layout.h" > "$work/caller.c"
	case "$variant" in borrowed*) printf '#define BORROWED_CONTEXT_CONTROL 1\n' >> "$work/caller.c";; esac
	run ruby -e 's=File.read(ARGV[0]); abort "missing provider boundary" unless s.sub!("/* OWNED_CONTEXT_PROVIDERS */",File.read(ARGV[1])); File.open(ARGV[2],"a") {|f| f.write(s)}' "$fixture/caller.c" "$fixture/owned.c" "$work/caller.c"
else
	cat "$work/root_layout.h" "$fixture/caller.c" > "$work/caller.c"
fi
printf '#define LLVM_CONTROL 1\n#define SWITCH_PREFIX "mehfn."\n' > "$work/reference.c"
cat "$work/caller.c" >> "$work/reference.c"
awk '/^\.text$/ { exit } { print }' "$stdlib/runtime/asm/context_linux_x86_64.s" > "$work/base.s"
for symbol in meh_tls_coro_get meh_tls_coro_set meh_tls_stack_limit_get meh_tls_stack_limit_set meh_stack_limit meh_current_fp meh_relocate_address meh_relocate_frame_chain meh_relocate_context meh_ctx_prepare meh_ctx_switch meh_ctx_restore meh_coro_bootstrap meh_coro_bootstrap_address; do
	awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/base.s"
done
for helper in Push Pop Resume; do
	printf '\n.text\n.globl mehfn.coroRoots%s\nmehfn.coroRoots%s:\n jmp rootabi.Root%s\n' "$helper" "$helper" "$helper" >> "$work/base.s"
done
if [ "$variant" != scalar ]; then
	cat "$work/bridges.s" "$stdlib/runtime/asm/callback_address_linux_x86_64.s" >> "$work/base.s"
fi
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/base.s"
for mode in native reference no-resume; do
	cp "$work/base.s" "$work/$mode.s"
	prefix=switches; if [ "$mode" = reference ]; then prefix=mehfn; fi
	printf '\n.text\n.globl mehfn.coroStart\nmehfn.coroStart:\n jmp %s.Body\n' "$prefix" >> "$work/$mode.s"
	if [ "$mode" = no-resume ]; then sed 's/jmp rootabi.RootResume/ret/' "$work/$mode.s" > "$work/modified.s"; mv "$work/modified.s" "$work/$mode.s"; fi
	run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/$mode.s" -o "$work/$mode.o"
done
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() { env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="${pipeline:-legacy}" "$compiler" build "$1" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$2"; }
execute() {
	if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$2";
	else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$2" "$1" -o "$work/check" && "$work/check"; fi
}
run native "$work/rootabi/main.meh" "$work/rootabi.o"
if [ "$variant" != scalar ]; then run native "$work/provider/main.meh" "$work/provider.o"; provider_object="$work/provider.o"; fi
for pipeline in legacy local registers; do
	run native "$work/source/main.meh" "$work/switches.o"
	for mode in native no-resume; do
		run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/switches.o" "$work/rootabi.o" $provider_object "$work/$mode.o" -o "$work/combined.o"
		if [ "$mode" = native ]; then run execute "$work/combined.o" "$work/caller.c";
		else
			result=0; execute "$work/combined.o" "$work/caller.c" > "$work/no-resume.log" 2>&1 || result=$?
			if [ "$result" != 1 ] || ! grep -F 'lost suspended root chain' "$work/no-resume.log" >/dev/null; then cat "$work/no-resume.log" >&2; exit 1; fi
		fi
	done
	printf 'PASS context switching, thread handoff, scheduler reset and paused-stack migration: native %s at 2/4/10 threads\n' "$pipeline"
done
reject() {
	printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
	if native "$work/source/main.meh" "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Unsupported context contract accepted\n' >&2; exit 1; fi
	grep -F "$1" "$work/rejected.log" >/dev/null || { cat "$work/rejected.log" >&2; exit 1; }
	cmp "$work/rejected.o" "$work/expected.o"
}
for symbol in meh_ctx_switch meh_ctx_restore meh_tls_coro_set; do
	cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
	run ruby -e 'p,name=ARGV; s=File.read(p); abort "missing context ABI" unless s.sub!(/^(extern fn #{name}\([^\n]*\))$/, "\\1 uint64"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh" "$symbol"
	reject 'coroutine context calls require the selected runtime bridge and exact word ABI'
done
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing restore ABI" unless s.sub!("extern fn meh_ctx_restore(to:uint64)","extern fn meh_ctx_restore(to:uint32)"); abort "missing restore call" unless s.sub!("meh_ctx_restore(rawLoadPtr(coro, CoroDescriptorReturnContextOffset))","meh_ctx_restore(uint32(rawLoadPtr(coro, CoroDescriptorReturnContextOffset)))"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
reject 'coroutine context calls require the selected runtime bridge and exact word ABI'
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing publication ABI" unless s.sub!("extern fn meh_tls_coro_set(value:uint64)","extern fn meh_tls_coro_set(value:int64)"); abort "missing publication call" unless s.sub!("meh_tls_coro_set(coro)","meh_tls_coro_set(int64(coro))"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
reject 'coroutine context calls require the selected runtime bridge and exact word ABI'
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); body=s[/^fn coroRootsResume\(.*?^}/m] or abort "missing resume helper"; changed=body.sub("(block:uint64)","(block:uint64) uint64").gsub("{ ret }","{ ret 0 }").sub(/\n}$/, "\n ret 0\n}"); File.write(p,s.sub(body,changed))' "$work/stdlib/runtime/runtime.meh"
reject 'coroutine switching requires the matching coroRootsResume provider'
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing resume helper" unless s.sub!("fn coroRootsResume(block:uint64)\n{","fn coroRootsResume(block:uint64)\n{ ResumeProbe()"); File.write(p,s+"\nextern fn ResumeProbe() uint64\n")' "$work/stdlib/runtime/runtime.meh"
reject 'coroRootsResume requires bounded nonmoving root maintenance'
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing resume helper" unless s.sub!(/^fn coroRootsResume\(.*?^}/m, ""); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
reject 'coroutine switching requires the matching coroRootsResume provider'
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing work body" unless s.sub!("value=Recur(n,coro,bait", "held=new ContextRecord{value:4}; checked=rawAddr(held)\n\tvalue=Recur(n,coro,bait"); abort "missing result store" unless s.sub!("rawStore64(coro,264,int64(value))", "if rawLoad64(checked,0)!=4 { value=0 }; rawStore64(coro,264,int64(value))"); File.write(p,s+"\nstruct ContextRecord { value:int64 }\n")' "$work/stdlib/runtime/runtime.meh"
reject 'coroutine switching requires supported frame contracts'
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
printf 'extern fn meh_ctx_switch(from:uint64,to:uint64)\nfn Run(n:int64) { meh_ctx_switch(0,0); if n>0 { Run(n-1) } }\n' > "$work/source/main.meh"
reject 'coroutine context calls require the selected runtime bridge and exact word ABI'
cp "$fixture/main.meh" "$work/source/main.meh"
cp "$work/runtime-original.meh" "$work/stdlib/runtime/runtime.meh"
# The LLVM controls execute the same bridges and live-value programme on
# stationary coroutine stacks. Native controls additionally copy/poison them.
if [ "$variant" != scalar ]; then
	mkdir "$work/reference-project"
	cp "$root"/mehc/*.meh "$work/reference-project/"
	cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/reference-project/"
	cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/reference-project/main.meh"
	: > "$work/reference-project/mehkfile"
	run "$compiler" build "$work/reference-project/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
	run "$work/reference" "$work/reference.meh" "$stdlib" "$work/control.ll"
	run "$work/reference" "$work/provider/main.meh" "$stdlib" "$work/provider.ll" provider
	provider_roots=provider.MehRuntimeAmd64CallbackFrames,provider.Retain,provider.Release,provider.ClassAlloc,provider.ListNew,provider.ListGrow,provider.ListRetain,provider.ListRelease,provider.StrRetain,provider.StrRelease,provider.StrCmp,provider.StrConcat,provider.BytesNew,provider.BytesGrow,provider.BytesAppend,provider.BytesRelease,provider.BytesSetlen,provider.RuntimeSetArgs,provider.RuntimeStartupArgv,provider.ListTeardownFinish
	run "${AMD64_RAW_OPT:-opt}" --passes=internalize,globaldce,verify "--internalize-public-api-list=$provider_roots" "$work/provider.ll" -o "$work/provider-base.bc"
else
	run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/reference.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/control.ll"
fi
run "${AMD64_RAW_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.Run,mehfn.Reset,mehfn.Body "$work/control.ll" -o "$work/control.bc"
for level in 0 2; do
	passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
	run "${AMD64_RAW_OPT:-opt}" "--passes=$passes" "$work/control.bc" -o "$work/optimised.bc"
	run "${AMD64_RAW_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/control.o"
	if [ "$variant" != scalar ]; then
		run "${AMD64_RAW_OPT:-opt}" "--passes=$passes" "$work/provider-base.bc" -o "$work/provider.bc"
		run "${AMD64_RAW_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/provider.bc" -o "$work/provider-llvm.o"
		provider_object="$work/provider-llvm.o"
	fi
	run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/control.o" "$work/rootabi.o" $provider_object "$work/reference.o" -o "$work/combined.o"
	run execute "$work/combined.o" "$work/reference.c"
	printf 'PASS context switching, thread handoff and live values: LLVM O%s at 2/4/10 threads\n' "$level"
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }
