source=File.read(ARGV[0])
found={}
keep=%w[mehfn.mapSet mehfn.mapHash mehfn.mapKeysEqual mehfn.hashBytes]
source=source.gsub(/^define [^\n]+\n.*?^}\n/m) do |body|
 header=body.lines.first
 name=header[/@([^\s(]+)\(/,1]
 if keep.include?(name)
  found[name]=true
  if ARGV[2]=='omit-incoming-roots' && name=='mehfn.mapSet'
   omitted=0
   body=body.gsub(/(= ptrtoint ptr %v(?:key|value)_\d+ to i64\n(?:[^\n]*\n){4}\s*store i64 )8(?=, ptr )/) { omitted+=1; $1+'0' }
   abort 'missing incoming slot root entries' unless omitted==2
  end
  body.sub(/^define internal /,'define ')
 else
  header.sub(/^define (?:internal )?/,'declare ').sub(/ \{\s*$/,"\n")
 end
end
abort "missing production map definitions" unless found.keys.sort==keep.sort
File.write(ARGV[1],source)
