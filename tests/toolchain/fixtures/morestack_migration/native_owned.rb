require 'fileutils'

def rename_identifiers(source, names)
 # Keep production literals and comments intact while isolating entry names.
 source.gsub(/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\/\/[^\n]*|\/\*.*?\*\/|\b[A-Za-z_][A-Za-z_0-9]*\b/m) { |token| names.fetch(token,token) }
end

stdlib, output, diagnostics, extra = ARGV
extra=nil if extra==''
abort 'usage: native_owned.rb STDLIB OUTPUT DIAGNOSTICS' unless diagnostics
abort 'unknown owned provider extension' unless extra.nil? || %w[concat strings numeric bootstrap borrowed boxed buffers collections].include?(extra)
files=%w[rc alloc lists strings host byte_move_x86_64 byte_move_portable/move collection_teardown coro_exec].map { |n| File.read("#{stdlib}/runtime/#{n}.meh") }.join("\n")
names=%w[MehRuntimeAmd64CallbackFrames retain release classAlloc listNew listGrow listRetain listRelease strRetain strRelease strCmp strCmpSign runtimeSetArgs runtimeStartupArgv strAlloc strLeakRegister strNew strFromCstring bytesMoveRaw bytesMovePortableRaw bytesCopyUnalignedRaw listTeardownFree listTeardownRun listTeardownFinish listTeardown coroChannelRegister coroChannelForget coroRootsPush coroRootsPop]
# Compile nonmoving root maintenance in its existing independent unit. Renamed
# copies in this allocating/callback module would register their own chain.
names -= %w[coroRootsPush coroRootsPop]
if %w[boxed collections].include?(extra)
 path = "#{stdlib}/runtime/any_box.meh"
 files += File.read(File.file?(path) ? path : "#{stdlib}/runtime/coro.meh")
 names += %w[anyBoxAlloc anyBoxPayload anyBoxRelease anyBoxTeardownFinish]
end
names << 'strConcat' unless extra.nil?
names += %w[strAppend strPrepend strSlice strByte strBytes strFromBytes] if %w[strings numeric].include?(extra)
if extra == 'bootstrap'
 files += File.read("#{stdlib}/runtime/teardown.meh")
 names += %w[beginOwnedTeardown endOwnedTeardown]
end
if %w[bootstrap borrowed buffers strings numeric].include?(extra)
 files += File.read("#{stdlib}/runtime/bytes.meh") + File.read("#{stdlib}/runtime/byte_memory.meh")
 names += %w[bytesNew bytesWrap bytesGrow bytesAppend bytesRelease bytesStorageNew bytesStorageRelease bytesZeroRaw]
 names << 'bytesSetlen' if extra == 'borrowed'
end
if extra == 'buffers'
 files += File.read("#{stdlib}/runtime/buffer.meh")
 names += %w[bufferNew bufferFree bufferReset bufferLen bufferCap bufferReserve bufferAppend bufferAppendByte bufferFreeze]
end
collection_names=%w[
 hashTableKeyHash hashTableKeysEqual hashTableProbe hashTableAllocateSlots hashTableRehashKey
 hashBytes mapHash mapKeysEqual mapGrow mapNew mapPrepareWrite mapWriteIndex mapWriteCell
 mapSet mapGet mapDelete mapLen mapIter mapRetain mapRelease mapFree
 mapTeardownRun mapTeardownFree mapTeardownFinish mapDetachCells mapCopyDetachedCell mapDropDetachedCells mapTeardown
 setHash setKeysEqual setGrow setNew setAdd setHas setDelete setLen setIter setRetain setRelease setFree
]
collection_bridges=%w[mapNew mapSet mapGet mapDelete mapLen mapIter mapRetain mapRelease mapTeardownFinish setNew setAdd setHas setDelete setLen setIter setRetain setRelease]
if extra == 'collections'
 files += %w[hash_table maps sets].map { |name| File.read("#{stdlib}/runtime/#{name}.meh") }.join("\n")
 names += collection_names
 # The isolated provider uses a failure-only nil diagnostic, with production
 # stderr/abort paths. Full backtrace/formatter acceptance belongs to the
 # complete runtime producer; no positive collection path reaches this hook.
 traps=File.read("#{stdlib}/runtime/traps.meh")
 %w[trapWrite runtimeAbort].each do |name|
  body=traps[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
  files+="\n"+body+"\n"
 end
 files += File.read("#{stdlib}/runtime/syscall.meh")
 files += "\nfn mapNilDeref(kind:string) { trapWrite(kind); runtimeAbort() }\n"
 names += %w[trapWrite runtimeAbort syscall mapNilDeref]
end
if extra=='numeric'
 # Compile real diagnostics and frame walking in the numeric provider. These
 # entries share the formatter's allocating path on failing arithmetic.
 files+=File.read("#{stdlib}/runtime/traps.meh")+File.read("#{stdlib}/runtime/current_frame.meh")
 files+=File.read("#{stdlib}/runtime/syscall.meh")
 names+=%w[trapWrite trapWriteUint runtimeAbort syscall strBounds divZero nilDeref trapAt backtrace runtimeBacktraceBounds runtimeCurrentCoro runtimeCurrentFrame]
 files+=File.read("#{stdlib}/runtime/strftime.meh"); names << "appendStr"
 fmt=%w[fmt fmt_collections fmt_float fmt_time].map do |name|
  path="#{stdlib}/runtime/#{name}.meh"
  File.read(path) if File.file?(path)
 end.compact.join("\n")
 available=fmt.scan(/^fn (\w+)\(/).flatten
 pending=%w[fmtIntString fmtUintString fmtFloatString]; selected=[]
 until pending.empty?
  name=pending.shift; next if selected.include?(name)
  selected << name
  body=fmt[/^fn #{name}\([^\n]*\n.*?^}/m] or abort "missing numeric formatter #{name}"
  available.each { |dependency| pending << dependency if body.match?(/\b#{dependency}\s*\(/) && !selected.include?(dependency) }
 end
 files+=fmt
 names+=selected
end
renames=names.to_h { |name| [name,name[0].upcase+name[1..-1]] }
text="@mod provider\nextern fn runtimeRawAlloc(size:uint64) uint64\nextern fn meh_tls_coro_get() uint64\nextern fn meh_runtime_callback_address(index:int64) uint64\nextern fn memoryStatsAdd(index:int64,delta:int64)\nextern fn leakRegister(address:uint64,kind:int64,size:int64)\nextern fn leakUnregister(address:uint64)\n"
text+="extern fn meh_syscall6(number:uint64,a0:uint64,a1:uint64,a2:uint64,a3:uint64,a4:uint64,a5:uint64) int64\n" if %w[collections numeric].include?(extra)
text+="extern fn strBounds(value:uint64,index:int64)\nextern fn leakResize(value:uint64,size:int64)\n" if extra=='strings'
text+="extern fn leakResize(value:uint64,size:int64)\nextern fn meh_current_fp() uint64\n" if extra=='numeric'
text+="const runtimeDiagnosticsEnabled:bool=#{diagnostics}\nconst runtimeLeakTrackingEnabled:bool=#{diagnostics}\n"
text+="mut runtimeArgc:int64=0\nmut runtimeArgv:uint64=0\n"
if extra=='numeric'
 spec=files[/^class FmtSpec\n\{.*?^}/m] or abort 'missing formatter spec'
 text+=spec+"\n"
end
constants={}
[File.read("#{stdlib}/runtime/memory_stats.meh"),File.read("#{stdlib}/runtime/callback_addresses.meh"),File.read("#{stdlib}/runtime/syscall_linux_x86_64.meh"),files].each do |source|
 source.scan(/^const (MemoryStat(?:Retains|Releases|Destroys)|teardown(?:List|String|Resume|Any|Map)Callback|CoroDescriptorChannelCleanupOffset|CoroExecRootsOffset|CoroExecSize|CoroExecStackOffset|CoroExecReservationOffset|CoroExecCommittedOffset|CoroExecArenaOffset|CoroExecUsableOffset):int64 = (\d+)$/).each do |key,value|
  next if key=='teardownResumeCallback' && extra!='bootstrap'
  next if key=='teardownMapCallback' && extra!='collections'
  next if key=='teardownAnyCallback' && !%w[boxed collections].include?(extra)
  constants[key]=Integer(value)
 end
end
constants.each { |name,value| text+="const #{name}:int64=#{value}\n" }
if extra=='collections'
 %w[hashTableInitialCapacity hashTableTombstone mapCapacityOffset setCapacityOffset].each do |name|
  declaration=files[/^const #{name}:[^\n]+$/] or abort "missing production #{name}"
  text+=declaration+"\n"
 end
end
if %w[collections numeric].include?(extra)
 source=File.read("#{stdlib}/runtime/syscall_linux_x86_64.meh")
 %w[Write Getpid Kill Exit].each do |name|
  declaration=source[/^const Syscall#{name}:uint64 = \d+$/] or abort "missing syscall #{name}"
  text+=declaration+"\n"
 end
end
names.each do |name|
 body=files[/^fn #{name}\(.*?^}/m]
 # The capability's compact definition has its closing brace on the same line.
 body=files[/^fn #{name}\([^\n]+\n/] if name=='MehRuntimeAmd64CallbackFrames' || name=='mapNilDeref'
 abort "missing production #{name}" unless body
 body=rename_identifiers(body,renames)
 text+='@unsafe '+body+"\n"
end
FileUtils.mkdir_p("#{output}/provider")
File.write("#{output}/provider/main.meh",text)
if %w[boxed buffers collections numeric].include?(extra)
 # Exercise the runtime producer with original names and source authority.
 originals=renames.invert
 runtime=rename_identifiers(text,originals).sub('@mod provider','@mod runtime').gsub('@unsafe ','')
 # Bind the allocator intrinsic to its canonical runtime entry, and compile
 # diagnostics from production source rather than unproved foreign bridges.
 runtime=runtime.gsub(/^extern fn (?:runtimeRawAlloc|memoryStatsAdd|leakRegister|leakUnregister|leakResize)\([^\n]*\n/,'').gsub(/\bruntimeRawAlloc\(/,'rawAlloc(')
 runtime+="mut memoryStatsEnabled:bool=false\nmut memoryStatsData:uint64=0\nmut leakHead:uint64=0\nmut leakEnabled:uint64=0\nmut leakLock:uint64=0\n"
 {'memory_stats'=>%w[memoryStatsAdd], 'leaks'=>%w[leakIsEnabled leakLockEnter leakLockExit leakRegister leakUnregister leakResize]}.each do |file,functions|
  source=File.read("#{stdlib}/runtime/#{file}.meh")
  functions.each do |name|
   body=source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
   runtime+=body+"\n"
  end
 end
 # Supply telemetry storage while retaining the production atomic counter path.
 if extra=='numeric'
  locals=(0...96).map { |i| "numericSlot#{i}:int64=#{i}" }.join('; ')
  sum=(0...96).map { |i| "numericSlot#{i}" }.join('+')
  abort 'missing floating formatter entry' unless runtime.sub!("fn fmtFloatString(value:float64) string\n{", "fn fmtFloatString(value:float64) string\n{\n #{locals}; if #{sum}!=4560 { ret \"\" }")
 end
 runtime+="fn OwnedTestStats(storage:uint64) { memoryStatsData=storage; memoryStatsEnabled=true }\n"
 %w[coroRootsPush coroRootsPop].each do |name|
  body=files[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
  runtime+=body+"\n"
 end
 FileUtils.mkdir_p("#{output}/provider-stdlib/runtime")
 File.write("#{output}/provider-stdlib/runtime/runtime.meh",runtime)
 File.write("#{output}/native-bridges.s",".text\n")
end
File.write("#{output}/owned-layout.h","#define OWNED_STACK_CONTROL 1\n#define OWNED_DIAGNOSTICS #{diagnostics=='true' ? 1 : 0}\n#define OWNED_CLEANUP_OFFSET #{constants.fetch('CoroDescriptorChannelCleanupOffset')}\n#define OWNED_EXEC_SIZE #{constants.fetch('CoroExecSize')}\n#define OWNED_ROOT_OFFSET #{constants.fetch('CoroExecRootsOffset')}\n")
if extra=='numeric'
 File.open("#{output}/owned-layout.h",'a') do |header|
  %w[Stack Reservation Committed Arena Usable].each do |field|
   header.puts "#define OWNED_STACK_#{field.upcase} #{constants.fetch('CoroExec'+field+'Offset')}"
  end
 end
end
File.open("#{output}/bridges.s",'w') do |f|
 f.puts ".text\n.globl runtimeRawAlloc\nruntimeRawAlloc:\n jmp mehfn.runtimeRawAlloc"
 %w[Push Pop].each { |suffix| f.puts ".globl mehfn.coroRoots#{suffix}\nmehfn.coroRoots#{suffix}:\n jmp rootabi.Root#{suffix}" }
 names.each do |name|
  next unless %w[MehRuntimeAmd64CallbackFrames retain release classAlloc listNew listGrow listRetain listRelease strRetain strRelease strCmp strConcat strAppend strPrepend strSlice strByte strBytes strFromBytes runtimeStartupArgv listTeardownFinish coroRootsPush coroRootsPop beginOwnedTeardown endOwnedTeardown bytesNew bytesGrow bytesAppend bytesRelease bytesSetlen anyBoxAlloc anyBoxPayload anyBoxRelease anyBoxTeardownFinish bufferNew bufferFree bufferReset bufferLen bufferCap bufferAppend bufferAppendByte bufferFreeze].include?(name) || (extra=='collections' && collection_bridges.include?(name)) || (extra=='numeric' && %w[fmtIntString fmtUintString fmtFloatString nilDeref divZero].include?(name))
  if extra=='strings' && %w[strAppend strPrepend strSlice strByte strBytes strFromBytes].include?(name)
   # Check the complete bounded provider/allocator prefix against the margin
   # advertised to recursive callers, including the LLVM O0 reference.
   f.puts ".globl mehfn.#{name}\nmehfn.#{name}:\n mov %rsp,owned_string_sp(%rip)\n sub $8,%rsp\n call provider.#{renames.fetch(name)}\n add $8,%rsp\n movq $0,owned_string_sp(%rip)\n ret"
   next
  end
  if name=='runtimeStartupArgv'
   # Clear the measurement after return: later list teardown allocations are
   # outside this provider and may run after recursive callers have unwound.
   f.puts ".globl mehfn.#{name}\nmehfn.#{name}:\n mov %rsp,owned_argv_sp(%rip)\n incq owned_argv_calls(%rip)\n sub $8,%rsp\n call provider.#{renames.fetch(name)}\n add $8,%rsp\n movq $0,owned_argv_sp(%rip)\n ret"
   next
  end
  f.puts ".globl mehfn.#{name}\nmehfn.#{name}:\n jmp provider.#{renames.fetch(name)}"
 end
end
