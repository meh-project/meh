require 'fileutils'
stdlib, fixture, work, variant = ARGV
exec_source = File.read("#{stdlib}/runtime/coro_exec.meh")
target = File.read("#{stdlib}/runtime/syscall_linux_x86_64.meh")
names = %w[CoroDescriptorReturnContextOffset CoroDescriptorStateOffset CoroExecRootsOffset]
constants = names.map do |name|
  value = (exec_source + target)[/^const #{name}:int64 = (\d+)$/, 1] or abort "missing #{name}"
  "const #{name}:int64=#{value}\n"
end.join
resume = exec_source[/^fn coroRootsResume\(.*?^}/m] or abort 'missing resume provider'
worker = File.read("#{stdlib}/runtime/coro.meh")[/^fn coroWorkerRun\(.*?^}/m] or abort 'missing worker'
reset = worker[/else\s*\{([^}]*rawStorePtr\(exec, CoroExecRootsOffset, 0\)[^}]*)\}/m, 1] or abort 'missing scheduler root reset'
runtime = File.read("#{fixture}/runtime.meh") + constants + resume + "\n" +
  File.read("#{stdlib}/runtime/context_bridge.meh").sub("@mod runtime\n", '') +
  "\nfn ResetRoots(coro:uint64) { exec=rawLoadPtr(coro,0); #{reset}\n}\n"
if variant == 'owned'
  runtime += File.read("#{fixture}/owned.meh")
  before = 'value:uint64=11'
  after = <<~MEH
    item=new ContextOwner(coro,n,bait)
    aliases=[item,item]
    seed="context"; text=seed+seed; words=[text,text]
    value:uint64=11
  MEH
  abort 'missing recursive value' unless runtime.sub!(before, after)
  before = 'if bait!=uint64(rawLoad64(coro,272)) { ret 0 }'
  after = before + "\n if item.value!=n or item.bits!=bait or aliases[0]!=item or aliases[1]!=item or len(text)!=14 or text!=\"contextcontext\" or words[0]!=text or words[1]!=text { ret 0 }"
  abort 'missing live-value boundary' unless runtime.sub!(before, after)
end
File.write("#{work}/stdlib/runtime/runtime.meh", runtime)
File.write("#{work}/runtime-original.meh", runtime)
flat = runtime.sub("@mod runtime\n", '').gsub(/^fn (coroRootsResume|meh_coro_context_run|meh_coro_start_context|meh_coro_park_context|ResetRoots)\(/, '@unsafe fn \1(')
File.write("#{work}/reference.meh", flat +
  File.read("#{fixture}/main.meh").sub("@mod switches\n", '').sub("@inc runtime\n", '').gsub('runtime.', ''))
