require 'fileutils'
require 'json'
stdlib, output, version_text = ARGV
abort 'usage: map_runtime_source.rb STDLIB OUTPUT COMPILER_VERSION' unless version_text
version=version_text[/\(([^()]+)\)/,1] or abort 'missing compiler version'
set=ARGV[3]=='set'
source=File.read("#{stdlib}/runtime/maps.meh")
source+=File.read("#{stdlib}/runtime/sets.meh") if set
text="@mod runtime\nextern fn mapGrow(mp:uint64)\nextern fn mapNilDeref(value:string)\n"
text="@mod runtime\nextern fn setGrow(sp:uint64)\nextern fn trapWrite(value:string)\nextern fn runtimeAbort()\n" if set
names=set ? %w[hashBytes setHash setKeysEqual setAdd] : %w[hashBytes mapHash mapKeysEqual mapSet]
names.each do |name|
 body=source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
 text+='@unsafe '+body+"\n"
end
prefix=set ? 'set' : 'native'
FileUtils.mkdir_p("#{output}/#{prefix}-stdlib/runtime")
FileUtils.mkdir_p("#{output}/#{prefix}-provider")
FileUtils.ln_s("#{stdlib}/os","#{output}/#{prefix}-stdlib/os")
File.write("#{output}/#{prefix}-stdlib/runtime/runtime.meh",text)
File.write("#{output}/#{prefix}-stdlib/runtime/manifest.json",JSON.generate(name:'grimdork.net/stdlib/runtime',latest:version))
# Expose the original private body without changing its arguments or behaviour.
entry=set ? 'fn Run(sp:uint64,key:uint64) { setAdd(sp,key) }' : 'fn Run(mp:uint64,key:uint64,value:uint64) { mapSet(mp,key,value) }'
File.write("#{output}/#{prefix}-provider/main.meh","@inc runtime\n@mod runtime\n#{entry}\n")
