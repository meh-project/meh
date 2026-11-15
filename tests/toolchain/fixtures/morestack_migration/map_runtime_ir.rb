source=File.read(ARGV[0])
found={}
keep=%w[mehfn.mapSet mehfn.mapHash mehfn.mapKeysEqual mehfn.hashBytes]
keep=%w[mehfn.setAdd mehfn.setHash mehfn.setKeysEqual mehfn.hashBytes] if ARGV[3]=='set'
if ARGV[3]=='environment'
 keep=%w[mehfn.envGetInto mehfn.runtimeEnvSetInto mehfn.runtimeEnvUnsetInto mehfn.envPairInto]
end
source=source.gsub(/^define [^\n]+\n.*?^}\n/m) do |body|
 header=body.lines.first
 name=header[/@([^\s(]+)\(/,1]
 if keep.include?(name)
  found[name]=true
  if ARGV[2]=='omit-incoming-roots' && %w[mehfn.mapSet mehfn.setAdd].include?(name)
   omitted=0
   body=body.gsub(/(= ptrtoint ptr %v(?:key|value)_\d+ to i64\n(?:[^\n]*\n){4}\s*store i64 )8(?=, ptr )/) { omitted+=1; $1+'0' }
   abort 'missing incoming slot root entries' unless omitted==(name=='mehfn.setAdd' ? 1 : 2)
  end
  omit=ARGV[2]=='omit-entry-root' && %w[mehfn.envGetInto mehfn.runtimeEnvSetInto mehfn.runtimeEnvUnsetInto].include?(name)
  omit ||= ARGV[2]=='omit-publisher-root' && name=='mehfn.envPairInto'
  if omit
   omitted=0
   body=body.gsub(/(= ptrtoint ptr %vresult_\d+ to i64\n(?:[^\n]*\n){4}\s*store i64 )8(?=, ptr )/) { omitted+=1; $1+'0' }
   abort 'missing environment output root entry' unless omitted==1
  end
  body.sub(/^define internal /,'define ')
 else
  header.sub(/^define (?:internal )?/,'declare ').sub(/ \{\s*$/,"\n")
 end
end
abort "missing production runtime definitions" unless found.keys.sort==keep.sort
File.write(ARGV[1],source)
