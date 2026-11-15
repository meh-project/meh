require 'fileutils'
require 'json'
stdlib, output, version_text = ARGV
version=version_text&.[](/\(([^()]+)\)/,1) or abort 'missing compiler version'
directory="#{output}/buffer-stdlib/runtime"
FileUtils.mkdir_p("#{directory}/byte_move_portable")
%w[byte_move_x86_64.meh byte_memory.meh byte_move_portable/move.meh].each do |name|
  text=File.read("#{stdlib}/runtime/#{name}").gsub(/^fn /,'@unsafe fn ')
  File.write("#{directory}/#{name}",text)
end
source=File.read("#{stdlib}/runtime/strings.meh")
text="@mod runtime\n"
%w[strAlloc strLeakRegister strNew strFromCstring].each do |name|
  body=source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
  text+='@unsafe '+body+"\n"
end
File.write("#{directory}/strings.meh",text)
File.write("#{directory}/runtime.meh","@mod runtime\nconst runtimeLeakTrackingEnabled:bool=true\n")
source=File.read("#{stdlib}/runtime/leaks.meh")
text="@mod runtime\n"
%w[leakHead leakEnabled leakLock].each do |name|
  declaration=source[/^mut #{name}:uint64 = 0$/,0] or abort "missing production #{name}"
  text+=declaration+"\n"
end
%w[leakRegister leakIsEnabled leakLockEnter leakLockExit].each do |name|
  body=source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
  text+='@unsafe '+body+"\n"
end
File.write("#{directory}/leaks.meh",text)
File.write("#{directory}/manifest.json",JSON.generate(name:'grimdork.net/stdlib/runtime',latest:version))
FileUtils.ln_s("#{stdlib}/os","#{output}/buffer-stdlib/os")
FileUtils.mkdir_p("#{output}/buffer-provider")
File.write("#{output}/buffer-provider/main.meh",<<~MEH)
  @inc runtime
  @mod runtime
  fn Move(destination:uint64,source:uint64,count:int64) { bytesMoveRaw(destination,source,count) }
  fn Portable(destination:uint64,source:uint64,count:int64) { bytesMovePortableRaw(destination,source,count) }
  fn Copy(destination:uint64,source:uint64,count:int64) { bytesCopyUnalignedRaw(destination,source,count) }
  fn Zero(destination:uint64,count:int64) { bytesZeroRaw(destination,count) }
  fn New(data:uint64,length:int64) string { ret strNew(data,length) }
  fn FromC(data:uint64) string { ret strFromCstring(data) }
MEH
