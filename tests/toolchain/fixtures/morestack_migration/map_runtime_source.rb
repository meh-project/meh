require 'fileutils'
require 'json'
stdlib, output, version_text = ARGV
abort 'usage: map_runtime_source.rb STDLIB OUTPUT COMPILER_VERSION' unless version_text
version=version_text[/\(([^()]+)\)/,1] or abort 'missing compiler version'
set=ARGV[3]=='set'
collections=ARGV[3]=='collections'
source=%w[maps hash_table].map { |name| File.read("#{stdlib}/runtime/#{name}.meh") }.join("\n")
source+=File.read("#{stdlib}/runtime/sets.meh") if set || collections
text="@mod runtime\nextern fn mapGrow(mp:uint64)\nextern fn mapNilDeref(value:string)\n"
text="@mod runtime\nextern fn setGrow(sp:uint64)\nextern fn trapWrite(value:string)\nextern fn runtimeAbort()\n" if set
text+="extern fn setGrow(sp:uint64)\nextern fn trapWrite(value:string)\nextern fn runtimeAbort()\n" if collections
names=set ? %w[hashBytes setHash setKeysEqual setAdd] : %w[hashBytes mapHash mapKeysEqual mapSet]
names=%w[hashBytes mapHash mapKeysEqual mapSet mapGet mapDelete mapIter setHash setKeysEqual setAdd setHas setDelete setIter] if collections
helpers=%w[hashTableKeyHash hashTableKeysEqual hashTableProbe mapWriteCell]
helpers+=%w[mapPrepareWrite mapWriteIndex] unless set
%w[hashTableTombstone mapCapacityOffset setCapacityOffset].each do |name|
 text+=(source[/^const #{name}:[^\n]+$/] or abort "missing production #{name}")+"\n"
end
(names+helpers).each do |name|
 body=source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
 text+='@unsafe '+body+"\n"
end
prefix=set ? 'set' : 'native'
prefix='collections' if collections
FileUtils.mkdir_p("#{output}/#{prefix}-stdlib/runtime")
FileUtils.mkdir_p("#{output}/#{prefix}-provider")
FileUtils.ln_s("#{stdlib}/os","#{output}/#{prefix}-stdlib/os")
File.write("#{output}/#{prefix}-stdlib/runtime/runtime.meh",text)
File.write("#{output}/#{prefix}-stdlib/runtime/manifest.json",JSON.generate(name:'grimdork.net/stdlib/runtime',latest:version))
# Expose the original private body without changing its arguments or behaviour.
entry=set ? 'fn Run(sp:uint64,key:uint64) { setAdd(sp,key) }' : 'fn Run(mp:uint64,key:uint64,value:uint64) { mapSet(mp,key,value) }'
if collections
 entry=names.map do |name|
  signature=source[/^fn #{name}\(([^\n]*)\) ([^\n{]+)\n/,0] || source[/^fn #{name}\(([^\n]*)\)\n/,0] or abort "missing signature #{name}"
  params=signature[/\(([^)]*)\)/,1]
  args=params.split(',').map { |p| p.split(':',2).first.strip }.join(',')
  returns=signature[/\) (.+)\n/,1]
  public_name=name[0].upcase+name[1..-1]
  "fn #{public_name}(#{params})#{returns ? ' '+returns : ''} { #{returns ? 'ret ' : ''}#{name}(#{args}) }"
 end.join("\n")
end
File.write("#{output}/#{prefix}-provider/main.meh","@inc runtime\n@mod runtime\n#{entry}\n")
