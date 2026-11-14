stdlib,output=ARGV
host=File.read("#{stdlib}/runtime/host.meh")
strings=File.read("#{stdlib}/runtime/strings.meh")
names=%w[runtimeSetArgs runtimeStartupArgv strFromCstring strNew strAlloc strLeakRegister]
renames=names.to_h { |name| [name,"Native#{name.sub(/^runtime/,'').sub(/^str/,'String')}"] }
text="mut runtimeArgc:int64=0\nmut runtimeArgv:uint64=0\nconst runtimeLeakTrackingEnabled:bool=true\nextern fn leakRegister(address:uint64,kind:int64,size:int64)\nextern fn ArgvBytesMove(destination:uint64,source:uint64,count:int64)\n"
names.each do |name|
 body=(host+"\n"+strings)[/^fn #{name}\(.*?^}/m] or abort "missing production #{name}"
 renames.each { |from,to| body=body.gsub(/\b#{Regexp.escape(from)}\b/,to) }
 body=body.gsub(/\bbytesMoveRaw\b/,'ArgvBytesMove')
 text+="@unsafe #{body}\n"
end
File.write(output,text)
