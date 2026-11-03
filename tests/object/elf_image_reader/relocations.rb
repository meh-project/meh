directory = ARGV.fetch(0)
[4, 8].each do |word|
  [false, true].each do |big|
    bytes = File.binread(File.join(directory, "wire-symbols-#{word * 8}-#{big ? 'be' : 'le'}.elf"))
    bytes << "\0" * (word * 10)
    put = lambda do |at, value, width|
      bytes[at, width] = [value].pack({ 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }.fetch(width))
    end
    header = word == 4 ? 52 : 64; shsize = word == 4 ? 40 : 64
    maximum = (1 << (word * 8)) - 1
    put.call(36 + word * 3, 7, 2)
    [[5, 9, 800, word * 4, word * 2], [6, 4, 800 + word * 4, word * 6, word * 3]].each do |index, kind, offset, size, entry|
      at = header + shsize * index
      [[4, kind, 4], [8 + word * 2, offset, word], [8 + word * 3, size, word],
       [8 + word * 4, 3, 4], [12 + word * 4, 2, 4], [16 + word * 4, word, word], [16 + word * 5, entry, word]].each do |field, value, width|
        put.call(at + field, value, width)
      end
    end
    symbol_shift = word == 4 ? 8 : 32; type_max = (1 << symbol_shift) - 1
    [[0, (1 << symbol_shift) | 1], [maximum, (2 << symbol_shift) | type_max]].each_with_index do |(offset, info), i|
      put.call(800 + i * word * 2, offset, word); put.call(800 + i * word * 2 + word, info, word)
    end
    [[0, 1 << symbol_shift, 1 << (word * 8 - 1)], [maximum, (2 << symbol_shift) | 1, maximum]].each_with_index do |(offset, info, addend), i|
      at = 800 + word * 4 + i * word * 3
      put.call(at, offset, word); put.call(at + word, info, word); put.call(at + word * 2, addend, word)
    end
    File.binwrite(File.join(directory, "wire-relocations-#{word * 8}-#{big ? 'be' : 'le'}.elf"), bytes)
    next unless word == 8 && !big
    original = bytes.dup
    { reloc_symbol_link: [header + shsize * 5 + 40, 2, 4], reloc_target: [header + shsize * 5 + 44, 7, 4],
      reloc_entry: [header + shsize * 5 + 56, 15, 8], reloc_size: [header + shsize * 5 + 32, 31, 8],
      reloc_symbol: [808, 3 << 32, 8], rela_entry: [header + shsize * 6 + 56, 23, 8],
      rela_symbol: [840, 3 << 32, 8], reloc_compressed: [header + shsize * 5 + 8, 0x800, 8] }.each do |name, (at, value, width)|
      bytes = original.dup; put.call(at, value, width)
      File.binwrite(File.join(directory, "bad-#{name}.elf"), bytes)
    end
  end
end
