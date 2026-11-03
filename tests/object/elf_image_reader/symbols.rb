directory = ARGV.fetch(0)
[4, 8].each do |word|
  [false, true].each do |big|
    bytes = "\0".b * 800
    put = lambda do |at, value, width|
      bytes[at, width] = [value].pack({ 1 => 'C', 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }.fetch(width))
    end
    header = word == 4 ? 52 : 64; shsize = word == 4 ? 40 : 64; symsize = word == 4 ? 16 : 24
    maximum = (1 << (word * 8)) - 1
    bytes[0, 7] = [127, 69, 76, 70, word / 4, big ? 2 : 1, 1].pack('C*')
    put.call(16, 1, 2); put.call(18, word == 4 ? 3 : 62, 2); put.call(20, 1, 4)
    put.call(24 + word * 2, header, word)
    [header, 0, 0, shsize, 5, 0].each_with_index { |v, i| put.call(28 + word * 3 + i * 2, v, 2) }
    strings = "\0payload\0absolute\0"; bytes[512, strings.bytesize] = strings
    sections = [ [0, 0, 0, 0, 0, 0, 0, 0], [3, 0, 512, strings.bytesize, 0, 0, 1, 0],
      [1, 3, 560, 8, 0, 0, word, 0], [2, 0, 600, symsize * 3, 1, 1, word, symsize], [18, 0, 720, 12, 3, 0, 4, 4] ]
    sections.each_with_index do |values, i|
      at = header + i * shsize
      offsets = [4, 8, 8 + word * 2, 8 + word * 3, 8 + word * 4, 12 + word * 4, 16 + word * 4, 16 + word * 5]
      widths = [4, word, word, word, 4, 4, word, word]
      values.each_with_index { |v, j| put.call(at + offsets[j], v, widths[j]) }
    end
    [[0, 0, 0, 0, 0, 0], [1, maximum, maximum, 0x12, 0x83, 0xffff], [9, maximum, 0, 0x21, 2, 0xfff1]].each_with_index do |values, i|
      at = 600 + i * symsize
      offsets = word == 4 ? [0, 4, 8, 12, 13, 14] : [0, 8, 16, 4, 5, 6]
      [4, word, word, 1, 1, 2].each_with_index { |width, j| put.call(at + offsets[j], values[j], width) }
    end
    put.call(724, 2, 4)
    File.binwrite(File.join(directory, "wire-symbols-#{word * 8}-#{big ? 'be' : 'le'}.elf"), bytes)
    next unless word == 8 && !big
    mutations = {
      symbol_entry: [header + shsize * 3 + 56, 23, 8], symbol_empty: [header + shsize * 3 + 32, 0, 8],
      symbol_strings: [header + shsize * 3 + 40, 2, 4], symbol_string_index: [624, strings.bytesize, 4],
      symbol_local_boundary: [header + shsize * 3 + 44, 0, 4], symbol_null_value: [608, 1, 8],
      symbol_section: [630, 5, 2], symbol_missing_indexes: [header + shsize * 4 + 4, 0, 4],
      symbol_extended_section: [724, 5, 4], symbol_unused_extended_index: [720, 2, 4],
      symbol_extended_count: [header + shsize * 4 + 32, 8, 8], symbol_extended_link: [header + shsize * 4 + 40, 2, 4],
      symbol_compressed: [header + shsize * 3 + 8, 0x800, 8], symbol_strings_framing: [512, 1, 1]
    }
    original = bytes.dup
    mutations.each do |key, (position, value, width)|
      bytes = original.dup; put.call(position, value, width)
      File.binwrite(File.join(directory, "bad-#{key}.elf"), bytes)
    end
    bytes = original.dup
    put.call(header + shsize * 2 + 4, 18, 4); put.call(header + shsize * 2 + 40, 3, 4)
    File.binwrite(File.join(directory, 'bad-symbol-duplicate-indexes.elf'), bytes)
  end
end
