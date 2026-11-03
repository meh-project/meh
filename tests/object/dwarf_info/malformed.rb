source, dir, version = ARGV
data = File.binread(source)
sections = {}
at = 32
data[16, 4].unpack1('V').times do
  kind, size = data[at, 8].unpack('V2')
  if kind == 0x19
    data[at + 64, 4].unpack1('V').times do |i|
      s = at + 72 + i * 80
      sections[data[s, 16].delete("\0")] = [data[s + 48, 4].unpack1('V'), data[s + 40, 8].unpack1('Q<')]
    end
  end
  at += size
end
info, = sections.fetch('__debug_info')
abbrev, = sections.fetch('__debug_abbrev')
strings, string_size = sections.fetch('__debug_str')
header = version == '5' ? 12 : 11
mutations = {
  'version' => [info + 4, [7].pack('v')],
  'length' => [info, [0xfffffff1].pack('V')],
  'root' => [info + header, "\0"],
  'abbrev-tag' => [abbrev + 1, "\0"],
  'abbrev-children' => [abbrev + 2, "\2"],
  'strings' => [strings, 'x' * string_size]
}
mutations['string-index'] = [info + header + 1, "\x7f"] if version == '5'
line, line_size = sections.fetch('__debug_line')
line_header = line + (version == '5' ? 12 : 10)
mutations.merge!({
  'line-version' => [line + 4, [7].pack('v')],
  'line-length' => [line, [0xfffffff1].pack('V')],
  'line-header-length' => [line_header - 4, [line_size + 1].pack('V')],
  'line-minimum' => [line_header, "\0"],
  'line-operations' => [line_header + 1, "\0"],
  'line-range' => [line_header + 4, "\0"],
  'line-opcode-base' => [line_header + 5, "\0"],
  'line-end' => [line + line_size - 1, "\2"]
})
if (range = sections['__debug_aranges'])
  offset, size = range
  mutations.merge!({
    'aranges-version' => [offset+4, [3].pack('v')],
    'aranges-address-size' => [offset+10, "\3"],
    'aranges-segment-size' => [offset+11, "\1"],
    'aranges-unit' => [offset+6, [11].pack('V')],
    'aranges-empty-range' => [offset+24, [0].pack('Q<')],
    'aranges-overflow' => [offset+24, [0xffffffffffffffff].pack('Q<')],
    'aranges-early-end' => [offset+16, "\0" * 16],
    'aranges-missing-end' => [offset+size-16, "\1"],
    'aranges-length' => [offset, [data[offset,4].unpack1('V')+1].pack('V')]
  })
end
if (apple = sections['__apple_names'])
  offset, = apple
  buckets = data[offset+8,4].unpack1('V')
  hashes = data[offset+12,4].unpack1('V')
  header = data[offset+16,4].unpack1('V')
  hash_array = offset + 20 + header + buckets * 4
  offset_array = hash_array + hashes * 4
  name = offset + data[offset_array,4].unpack1('V')
  mutations.merge!({
    'apple-magic' => [offset, [0].pack('V')],
    'apple-version' => [offset+4, [2].pack('v')],
    'apple-hash-function' => [offset+6, [1].pack('v')],
    'apple-bucket-count' => [offset+8, [0xffffffff].pack('V')],
    'apple-hash-count' => [offset+12, [0xffffffff].pack('V')],
    'apple-header-size' => [offset+16, [4].pack('V')],
    'apple-atom-count' => [offset+24, [0xffffffff].pack('V')],
    'apple-atom-form' => [offset+30, [15].pack('v')],
    'apple-data-offset' => [offset_array, [0].pack('V')],
    'apple-name' => [name, [0].pack('V')],
    'apple-entry-count' => [name+4, [0xffffffff].pack('V')],
    'apple-die-reference' => [name+8, [0].pack('V')]
  })
  bucket = (0...buckets).find { |i| data[offset+20+header+i*4,4].unpack1('V') != 0xffffffff }
  mutations['apple-bucket-start'] = [offset+20+header+bucket*4, [hashes].pack('V')] if bucket
end
if (names = sections['__debug_names'])
  offset, size = names
  cu, local, foreign, buckets, count, abbrev_size, aug_size = data[offset+8,28].unpack('V7')
  units = offset + 36 + (aug_size+3)/4*4
  bucket_array = units + (cu+local)*4 + foreign*8
  hashes = bucket_array + buckets*4
  string_offsets = hashes + (buckets > 0 ? count*4 : 0)
  entry_offsets = string_offsets + count*4
  abbrevs = entry_offsets + count*4
  pool = abbrevs + abbrev_size
  mutations.merge!({
    'names-version' => [offset+4, [4].pack('v')],
    'names-length' => [offset, [0xfffffff1].pack('V')],
    'names-unit-count' => [offset+8, [0xffffffff].pack('V')],
    'names-count' => [offset+24, [0xffffffff].pack('V')],
    'names-abbrev-size' => [offset+28, [0xffffffff].pack('V')],
    'names-augmentation-size' => [offset+32, [0xffffffff].pack('V')],
    'names-unit-boundary' => [units, [1].pack('V')],
    'names-bucket-start' => [bucket_array, [count+1].pack('V')],
    'names-hash' => [hashes, [0].pack('V')],
    'names-string' => [string_offsets, [0xffffffff].pack('V')],
    'names-entry-offset' => [entry_offsets, [size].pack('V')],
    'names-abbreviation' => [abbrevs, "\x7f"],
    'names-form' => [abbrevs+3, "\1"],
    'names-entry-code' => [pool, "\x7f"],
    'names-die' => [pool+1, [0].pack('V')],
    'names-terminator' => [offset+size-1, "\x7f"]
  })
end
mutations.each do |name, (offset, bytes)|
  copy = data.dup
  copy[offset, bytes.bytesize] = bytes
  File.binwrite(File.join(dir, "invalid-dwarf-#{version}-#{name}.image"), copy)
end
