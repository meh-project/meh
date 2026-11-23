#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
fixture="$root/tests/toolchain/fixtures/amd64_runtime_tls"
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-threads.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
	else printf 'Thread artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir "$work/source" "$work/deny"
: > "$work/mehkfile"
cp "$fixture/thread.meh" "$work/source/main.meh"
cp -R "$stdlib" "$work/stdlib"
rm -rf "$work/stdlib/runtime"; mkdir "$work/stdlib/runtime"
cp "$fixture/thread_runtime.meh" "$work/stdlib/runtime/runtime.meh"
awk '/^\.text$/ { exit } { print }' "$stdlib/runtime/asm/context_linux_x86_64.s" > "$work/support.s"
for symbol in meh_tls_worker_get meh_tls_worker_set meh_tls_coro_get meh_tls_coro_set meh_tls_stack_limit_get meh_tls_stack_limit_set meh_stack_limit; do
	awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
done
awk '/^\.globl meh_native_thread_create$/ { found=1 } /^\.globl meh_native_cond_signal$/ { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
cat "$fixture/thread_probe.s" >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() { env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="${pipeline:-legacy}" "$compiler" build "$work/source/main.meh" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$1"; }
execute() {
	if [ -n "${AMD64_THREAD_RUNNER:-}" ]; then "$AMD64_THREAD_RUNNER" "$1" "$2";
	else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$2" "$1" -Wl,--wrap=pthread_create,--wrap=pthread_join,--wrap=dladdr,--wrap=flock -ldl -o "$work/check" && "$work/check"; fi
}
for pipeline in legacy local registers; do
	run native "$work/threads.o"
	run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/threads.o" "$work/support.o" -o "$work/combined.o"
	run execute "$work/combined.o" "$fixture/thread.c"
	printf 'PASS native thread host-stack bridge: %s at 2/4/10 threads\n' "$pipeline"
done
# The native aliases are a link-time capability: an older provider must not
# silently run an unbounded libc call on a copied coroutine stack.
sed '/^\.globl meh_native_.*_host$/d; /^meh_native_.*_host:$/d' "$work/support.s" > "$work/old.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/old.s" -o "$work/old.o"
run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/threads.o" "$work/old.o" -o "$work/combined.o"
result=0; execute "$work/combined.o" "$fixture/thread.c" > "$work/old.log" 2>&1 || result=$?
if [ "$result" != 1 ] || ! grep -E 'undefined (reference to|symbol:)' "$work/old.log" >/dev/null || ! grep -F 'meh_native_thread_create_host' "$work/old.log" >/dev/null || ! grep -F 'meh_native_dladdr_host' "$work/old.log" >/dev/null || ! grep -F 'meh_native_flock_host' "$work/old.log" >/dev/null; then cat "$work/old.log" >&2; exit 1; fi
reject() {
	printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
	if native "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Unsupported thread ABI accepted\n' >&2; exit 1; fi
	grep -F 'recursive calls require runtime stack growth' "$work/rejected.log" >/dev/null || { cat "$work/rejected.log" >&2; exit 1; }
	cmp "$work/expected.o" "$work/rejected.o"
}
for symbol in meh_native_thread_create meh_native_thread_join dladdr; do
	for result in uint64 int32; do
		run ruby -e 'source,name,type=ARGV; s=File.read(source); abort "missing thread ABI" unless s.sub!(/^(extern fn #{name}\([^\n]*\)) int64$/, "\\1 #{type}"); abort "missing thread result" unless s.gsub!(/ret (#{name}\([^\n]*?\))/, "ret int64(\\1)"); File.write(source,s)' "$work/stdlib/runtime/runtime.meh" "$symbol" "$result"
		reject
		cp "$fixture/thread_runtime.meh" "$work/stdlib/runtime/runtime.meh"
	done
done
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing join call" unless s.sub!("ret meh_native_thread_join(thread,argument)","ret meh_native_thread_join_host(thread,argument)"); File.write(p,s+"\nextern fn meh_native_thread_join_host(thread:uint64,result:uint64) int64\n")' "$work/stdlib/runtime/runtime.meh"
reject
cp "$fixture/thread_runtime.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing lookup ABI" unless s.sub!("extern fn dladdr(address:uint64,information:uint64)","extern fn dladdr(address:uint32,information:uint64)"); abort "missing lookup argument" unless s.sub!("ret dladdr(address,information)","ret dladdr(uint32(address),information)"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
reject
cp "$fixture/thread_runtime.meh" "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing lookup call" unless s.sub!("ret dladdr(address,information)","ret meh_native_dladdr_host(address,information)"); File.write(p,s+"\nextern fn meh_native_dladdr_host(address:uint64,information:uint64) int64\n")' "$work/stdlib/runtime/runtime.meh"
reject
cp "$fixture/thread_runtime.meh" "$work/stdlib/runtime/runtime.meh"
for part in fd operation result; do
	for type in uint32 int64; do
		run ruby -e 'path,part,type=ARGV;s=File.read(path);if part=="result";abort "missing flock result" unless s.sub!(/^(extern fn flock\([^\n]*\)) int32$/,"\\1 #{type}");s.sub!("ret flock(fd,operation)","ret int32(flock(fd,operation))");else;abort "missing flock parameter" unless s.sub!("#{part}:int32)","#{part}:#{type})") || s.sub!("#{part}:int32,","#{part}:#{type},");s.sub!("ret flock(fd,operation)",part=="fd" ? "ret flock(#{type}(fd),operation)" : "ret flock(fd,#{type}(operation))");end;File.write(path,s)' "$work/source/main.meh" "$part" "$type"
		reject
		cp "$fixture/thread.meh" "$work/source/main.meh"
	done
done
run ruby -e 'p=ARGV[0];s=File.read(p);abort "missing flock call" unless s.sub!("ret flock(fd,operation)","ret meh_native_flock_host(fd,operation)");File.write(p,s+"\nextern fn meh_native_flock_host(fd:int32,operation:int32) int32\n")' "$work/source/main.meh"
reject
cp "$fixture/thread.meh" "$work/source/main.meh"
run ruby -e 'runtime=File.read(ARGV[0]).sub("@mod runtime\n",""); caller=File.read(ARGV[1]).sub("@mod threads\n","").sub("@inc runtime\n","").gsub("runtime.Read","Read"); File.write(ARGV[2],runtime+caller)' "$fixture/thread_runtime.meh" "$fixture/thread.meh" "$work/reference.meh"
cp "$work/reference.meh" "$work/source/main.meh"
reject
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ]; then
	run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/reference.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/control.ll"
	run "${AMD64_RAW_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.Call,mehfn.Image,mehfn.Lock "$work/control.ll" -o "$work/control.bc"
	printf '#define THREAD_PREFIX "mehfn."\n#define LLVM_CONTROL 1\n' > "$work/reference.c"
	cat "$fixture/thread.c" >> "$work/reference.c"
	for level in 0 2; do
		passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
		run "${AMD64_RAW_OPT:-opt}" "--passes=$passes" "$work/control.bc" -o "$work/optimised.bc"
		run "${AMD64_RAW_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/reference.o"
		run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/reference.o" "$work/support.o" -o "$work/combined.o"
		run execute "$work/combined.o" "$work/reference.c"
		printf 'PASS thread ABI and host-stack bridge: LLVM O%s at 2/4/10 threads\n' "$level"
	done
fi
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }
