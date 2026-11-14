require 'fileutils'
require 'json'
stdlib, output, version_text = ARGV
abort 'usage: map_runtime_source.rb STDLIB OUTPUT COMPILER_VERSION' unless version_text
version=version_text[/\(([^()]+)\)/,1] or abort 'missing compiler version'
source=File.read("#{stdlib}/runtime/maps.meh")
text="@mod runtime\nextern fn mapGrow(mp:uint64)\nextern fn mapNilDeref(value:string)\n"
%w[hashBytes mapHash mapKeysEqual mapSet].each do |name|
 body=source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
 text+='@unsafe '+body+"\n"
end
FileUtils.mkdir_p("#{output}/native-stdlib/runtime")
FileUtils.mkdir_p("#{output}/native-provider")
FileUtils.ln_s("#{stdlib}/os","#{output}/native-stdlib/os")
File.write("#{output}/native-stdlib/runtime/runtime.meh",text)
File.write("#{output}/native-stdlib/runtime/manifest.json",JSON.generate(name:'grimdork.net/stdlib/runtime',latest:version))
# Expose the original private body without changing its arguments or behaviour.
File.write("#{output}/native-provider/main.meh","@inc runtime\n@mod runtime\nfn Run(mp:uint64,key:uint64,value:uint64) { mapSet(mp,key,value) }\n")
