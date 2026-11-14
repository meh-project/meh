require 'fileutils'
require 'json'
stdlib, output, version_text, provider = ARGV
version = version_text&.[](/\(([^()]+)\)/, 1) or abort 'missing compiler version'
FileUtils.mkdir_p("#{output}/buffer-stdlib/runtime")
FileUtils.mkdir_p("#{output}/buffer-provider")
FileUtils.ln_s("#{stdlib}/os", "#{output}/buffer-stdlib/os")
# Compile the actual SDK bodies, adding unsafe context for the raw-memory
# intrinsics normally supplied by runtime compilation. Keep all signatures.
source = File.read("#{stdlib}/runtime/buffer.meh").gsub(/^fn /, '@unsafe fn ')
source << "\nextern fn bytesWrap(count:int64,items:uint64) []byte\nextern fn bytesNew(count:int64) []byte\nextern fn bytesMoveRaw(destination:uint64,source:uint64,count:int64)\n"
File.write("#{output}/buffer-stdlib/runtime/buffer.meh", source)
File.write("#{output}/buffer-stdlib/runtime/manifest.json",
           JSON.generate(name:'grimdork.net/stdlib/runtime',latest:version))
entries = {
  'New' => ['capacity:int64', 'buffer', 'bufferNew(capacity)'],
  'Free' => ['address:uint64', '', 'bufferFree(address)'],
  'Reset' => ['address:uint64', '', 'bufferReset(address)'],
  'Len' => ['address:uint64', 'int64', 'bufferLen(address)'],
  'Cap' => ['address:uint64', 'int64', 'bufferCap(address)'],
  'Reserve' => ['address:uint64,extra:int64', '', 'bufferReserve(address,extra)'],
  'Append' => ['address:uint64,data:uint64', '', 'bufferAppend(address,data)'],
  'AppendByte' => ['address:uint64,value:int64', '', 'bufferAppendByte(address,value)'],
  'Freeze' => ['address:uint64', '[]byte', 'bufferFreeze(address)']
}
wrappers = "@inc runtime\n@mod runtime\n"
assembly = ".text\n"
entries.each do |name, (params, result, call)|
  wrappers << "fn #{name}(#{params}) #{result} { #{result.empty? ? '' : 'ret '}#{call} }\n"
  symbol = "mehfn.buffer#{name}"
  assembly << ".globl #{symbol}\n#{symbol}:\n jmp nativeBuffer.#{name}\n"
end
%w[bytesWrap bytesNew bytesMoveRaw].each do |name|
  assembly << ".globl #{name}\n#{name}:\n jmp mehfn.#{name}\n"
end
assembly << ".section .note.GNU-stack,\"\",@progbits\n"
File.write("#{output}/buffer-provider/main.meh", wrappers)
File.write("#{output}/buffer-support.s", assembly)
ir = File.read(provider)
# Remove every LLVM buffer implementation, including the internal reserve
# helper. No successful native-provider run may silently use an LLVM body.
entries.keys.each do |name|
  pattern = /^define ([^\n]*@mehfn\.buffer#{name}\([^\n]*\))[^\n]*\{\n.*?^}\n/m
  count = 0
  ir = ir.gsub(pattern) { count += 1; "declare #{$1}\n" }
  abort "expected one LLVM buffer#{name} body, got #{count}" unless count == 1
end
File.write("#{output}/without-buffers.ll", ir)
