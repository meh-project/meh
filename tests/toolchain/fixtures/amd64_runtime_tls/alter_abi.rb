path, original, replacement, conversion = ARGV
source = File.read(path)
abort 'missing leaf declaration' unless source.sub!(original, replacement)
casts = {
  'cstring-value' => ['strlen(value)', 'strlen(uint32(value))'],
  'profile-interval' => ['meh_profile_install(interval)', 'meh_profile_install(int32(interval))'],
  'crc-length' => ['meh_crc32_ieee_native(data,length)', 'meh_crc32_ieee_native(data,int32(length))'],
  'crc-seed' => ['meh_crc32_ieee_update_native(data,length,crc)', 'meh_crc32_ieee_update_native(data,length,uint64(crc))'],
  'crc-native-result' => ['ret meh_crc32_ieee_native(data,length)', 'ret int64(meh_crc32_ieee_native(data,length))'],
  'crc-update-result' => ['ret meh_crc32_ieee_update_native(data,length,crc)', 'ret int64(meh_crc32_ieee_update_native(data,length,crc))'],
  'crc-available-result' => ['ret meh_crc32_ieee_available_native()', 'ret int64(meh_crc32_ieee_available_native())'],
  'context-delta' => ['meh_relocate_context(context,oldBase,oldTop,delta)',
                      'meh_relocate_context(context,oldBase,oldTop,uint64(delta))'],
  'frame-delta' => ['meh_relocate_frame_chain(copyLo,fp,oldTop,newTop,delta)',
                    'meh_relocate_frame_chain(copyLo,fp,oldTop,newTop,uint64(delta))']
}
if (operands = casts[conversion])
  abort 'missing relocation operand' unless source.sub!(*operands)
elsif !conversion.empty?
  abort 'missing callback operand' unless source.sub!('meh_runtime_callback_address(index)', "meh_runtime_callback_address(#{conversion}(index))")
end
File.write(path, source)
