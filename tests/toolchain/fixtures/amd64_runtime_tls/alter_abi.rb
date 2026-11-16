path, original, replacement, conversion = ARGV
source = File.read(path)
abort 'missing leaf declaration' unless source.sub!(original, replacement)
casts = {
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
