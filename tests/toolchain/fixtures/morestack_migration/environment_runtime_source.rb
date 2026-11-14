require 'fileutils'
require 'json'
stdlib, output, version_text = ARGV
version = version_text&.[](/\(([^()]+)\)/, 1) or abort 'missing compiler version'
source = File.read("#{stdlib}/runtime/env.meh")
text = "@mod runtime\nextern fn strRetain(value:uint64)\n"
# The native producer returns an immortal string without a callback. The
# independent LLVM producer below also migrates while obtaining the pair.
text << "fn envGet(key:string) string,bool { ret \"value\",true }\n"
text << "fn runtimeEnvSet(key:string,text:string) string,bool { ret \"value\",false }\n"
text << "fn runtimeEnvUnset(key:string) string,bool { ret \"value\",true }\n"
%w[envGetInto runtimeEnvSetInto runtimeEnvUnsetInto envPairInto].each do |name|
  body = source[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
  text << '@unsafe ' + body + "\n"
end
FileUtils.mkdir_p("#{output}/environment-stdlib/runtime")
FileUtils.mkdir_p("#{output}/environment-provider")
FileUtils.ln_s("#{stdlib}/os", "#{output}/environment-stdlib/os")
File.write("#{output}/environment-stdlib/runtime/runtime.meh", text)
File.write("#{output}/environment-stdlib/runtime/manifest.json",
           JSON.generate(name:'grimdork.net/stdlib/runtime', latest:version))
File.write("#{output}/environment-provider/main.meh", "@inc runtime\n@mod runtime\nfn Run(result:uint64,key:string) { envGetInto(result,key) }\nfn Set(result:uint64,key:string) { runtimeEnvSetInto(result,key,key) }\nfn Unset(result:uint64,key:string) { runtimeEnvUnsetInto(result,key) }\n")
