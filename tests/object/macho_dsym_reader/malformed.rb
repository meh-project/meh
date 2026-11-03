source, dir = ARGV
data = File.binread(source)
sections = []
at = 32
data[16, 4].unpack1('V').times do
  kind, size = data[at, 8].unpack('V2')
  if kind == 0x19
    count = data[at + 64, 4].unpack1('V')
    count.times do |i|
      section = at + 72 + i * 80
      sections << [section, data[section, 16].delete("\0"), data[section + 16, 16].delete("\0")]
    end
  end
  at += size
end
runtime = sections.find { |_, name, segment| segment == '__TEXT' && name == '__text' }&.first or abort 'missing runtime section'
debug = sections.find { |_, name, segment| segment == '__DWARF' && name == '__debug_info' }&.first or abort 'missing debug info'
mutations = {
  'runtime-type' => [12, [2].pack('V')],
  'fileless-offset' => [runtime + 48, [4].pack('V')],
  'fileless-relocations' => [runtime + 56, [32, 1].pack('V2')],
  'debug-offset' => [debug + 48, [data.bytesize + 1].pack('V')],
  'debug-size' => [debug + 40, [0xffffffffffffffff].pack('Q<')],
  'file-type' => [12, [12].pack('V')]
}
mutations.each do |name, (offset, bytes)|
  copy = data.dup
  copy[offset, bytes.bytesize] = bytes
  File.binwrite(File.join(dir, "bad-#{name}.image"), copy)
end
