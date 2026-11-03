source, dir, version = ARGV
data = File.binread(source)
sections = {}
at = 32
data[16,4].unpack1('V').times do
  kind, size = data[at,8].unpack('V2')
  if kind == 0x19
    data[at+64,4].unpack1('V').times do |i|
      s = at + 72 + i * 80
      sections[data[s,16].delete("\0")] = [data[s+48,4].unpack1('V'), data[s+40,8].unpack1('Q<')]
    end
  end
  at += size
end
mutations = {}
if version == '5'
  %w[__debug_rnglists __debug_loclists].each do |name|
    offset, size = sections.fetch(name)
    abort 'fixture needs DWARF32 lists without offset entries' unless data[offset,4].unpack1('V') != 0xffffffff && data[offset+8,4].unpack1('V') == 0
    abort 'fixture needs indexed base and offset pair' unless data.getbyte(offset+12) == 1 && data.getbyte(offset+14) == 4
    mutations["#{name}-version"] = [offset+4, "\4"]
    mutations["#{name}-segment"] = [offset+7, "\1"]
    mutations["#{name}-count"] = [offset+8, [0xffffffff].pack('V')]
    mutations["#{name}-opcode"] = [offset+12, "\xff"]
    mutations["#{name}-address-index"] = [offset+13, "\x7f"]
    mutations["#{name}-reversed"] = [offset+15, "\x7f"]
    mutations["#{name}-end"] = [offset+size-1, "\x08"]
  end
else
  %w[__debug_ranges __debug_loc].each do |name|
    offset, size = sections.fetch(name)
    mutations["#{name}-end"] = [offset+size-16, "\1"]
    last = data[offset+8,8].unpack1('Q<')
    mutations["#{name}-reversed"] = [offset, [last+1].pack('Q<')]
  end
  offset, = sections.fetch('__debug_loc')
  mutations['expression-size'] = [offset+16, [65535].pack('v')]
end
mutations.each do |name, (offset, bytes)|
  copy = data.dup; copy[offset,bytes.bytesize] = bytes.b
  File.binwrite(File.join(dir,"invalid-dwarf-list-#{version}-#{name}.image"),copy)
end
