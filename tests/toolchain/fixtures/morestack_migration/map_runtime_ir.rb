source=File.read(ARGV[0])
found={}
incoming_body=%w[mapSet setAdd].to_h { |name| public='mehfn.'+name; private='meh.private.runtime.frame.'+name; [name,source.include?('@'+private+'(') ? private : public] }
environment_body=%w[envGetInto runtimeEnvSetInto runtimeEnvUnsetInto envPairInto].to_h { |name| public='mehfn.'+name; private='meh.private.runtime.frame.'+name; [name,source.include?('@'+private+'(') ? private : public] }
keep=%w[mehfn.mapSet mehfn.mapHash mehfn.mapKeysEqual mehfn.hashBytes]
keep=%w[mehfn.setAdd mehfn.setHash mehfn.setKeysEqual mehfn.hashBytes] if ARGV[3]=='set'
keep=%w[hashBytes mapHash mapKeysEqual mapSet mapGet mapDelete mapIter setHash setKeysEqual setAdd setHas setDelete setIter].map { |name| 'mehfn.'+name } if ARGV[3]=='collections'
if [nil,'set','collections'].include?(ARGV[3])
 helpers=%w[hashTableKeyHash hashTableKeysEqual hashTableProbe mapWriteCell]
 helpers+=%w[mapPrepareWrite mapWriteIndex] unless ARGV[3]=='set'
 keep+=helpers.map { |name| 'mehfn.'+name }
end
keep=%w[mehfn.Load mehfn.Store mehfn.TypedLoad mehfn.TypedStore mehfn.AtomicAdd mehfn.ReferenceLoad mehfn.ReferenceStore mehfn.MovedString mehfn.coroFrameRegister mehfn.coroFrameForget mehfn.coroFrameRelease frame_release_frame_string] if ARGV[3]=='raw-operands'
buffer_entries=%w[bytesMoveRaw bytesMovePortableRaw bytesCopyUnalignedRaw bytesZeroRaw strNew strFromCstring].map { |name| 'mehfn.'+name }
keep=buffer_entries+%w[strAlloc strLeakRegister leakRegister leakIsEnabled leakLockEnter leakLockExit].map { |name| 'mehfn.'+name } if ARGV[3]=='buffers'
if ARGV[3]=='environment'
 keep=%w[mehfn.envGetInto mehfn.runtimeEnvSetInto mehfn.runtimeEnvUnsetInto mehfn.envPairInto]
end
source=source.gsub(/^define [^\n]+\n.*?^}\n/m) do |body|
 header=body.lines.first
 name=header[/@([^\s(]+)\(/,1]
 entry=name&.sub(/^meh\.private\.runtime\.frame\./,'mehfn.')
 if keep.include?(name) || keep.include?(entry)
  found[name]=true if keep.include?(name)
  body=body.gsub(/^  call void @mehfn\.coroRootsPush\([^\n]+\n/,'') if ARGV[2]=='omit-registration'
  if ARGV[2]=='omit-buffer-entry-registration' && buffer_entries.include?(name)
   abort 'missing protected buffer entry' unless body.include?('@meh.private.runtime.frame.')
   abort 'missing buffer entry push/pop pair' unless body.scan(/^  call void @mehfn\.coroRoots(?:Push|Pop)\([^\n]*\n/).length==2
   body=body.gsub(/^  call void @mehfn\.coroRoots(?:Push|Pop)\([^\n]*\n/,'')
  end
  if ARGV[2]=='omit-entry-registration' && environment_body.keys.any? { |entry_name| name=='mehfn.'+entry_name }
   abort 'missing protected environment entry' unless body.include?('@meh.private.runtime.frame.')
   omitted=body.scan(/^  call void @mehfn\.coroRootsPush\([^\n]+\n/).length
   abort 'missing environment entry registration' unless omitted==1
   body=body.gsub(/^  call void @mehfn\.coroRootsPush\([^\n]+\n/,'')
  end
  if ARGV[2]=='omit-incoming-roots' && incoming_body.values.include?(name)
   omitted=0
   body=body.gsub(/(= ptrtoint ptr %v(?:key|value)_\d+ to i64\n(?:[^\n]*\n){4}\s*store i64 )8(?=, ptr )/) { omitted+=1; $1+'0' }
   abort 'missing incoming slot root entries' unless omitted==(name.end_with?('.setAdd') ? 1 : 2)
  end
  omit=ARGV[2]=='omit-entry-root' && environment_body.values_at('envGetInto','runtimeEnvSetInto','runtimeEnvUnsetInto').include?(name)
  omit ||= ARGV[2]=='omit-publisher-root' && name==environment_body['envPairInto']
  if omit
   omitted=0
   body=body.gsub(/(= ptrtoint ptr %vresult_\d+ to i64\n(?:[^\n]*\n){4}\s*store i64 )8(?=, ptr )/) { omitted+=1; $1+'0' }
   abort 'missing environment output root entry' unless omitted==1
  end
  keep.include?(name) ? body.sub(/^define internal /,'define ') : body
 else
  header.sub(/^define (?:internal |weak )?/,'declare ').sub(/ \{\s*$/,"\n")
 end
end
abort "missing production runtime definitions" unless found.keys.sort==keep.sort
File.write(ARGV[1],source)
