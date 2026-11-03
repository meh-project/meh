# Packed RELR words are independent of relocation opcodes and symbol tables.
directory = ARGV.fetch(0)
def relr_image(word, big, values)
  header = word == 4 ? 52 : 64; shsize = word == 4 ? 40 : 64
  bytes = "\0".b * (512 + values.length * word)
  put = lambda do |at, value, width|
    bytes[at, width] = [value].pack({ 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }.fetch(width))
  end
  bytes[0, 7] = [127, 69, 76, 70, word / 4, big ? 2 : 1, 1].pack('C*')
  put.call(16, 3, 2); put.call(18, word == 4 ? 3 : 62, 2); put.call(20, 1, 4)
  put.call(24 + word * 2, header, word)
  [header, 0, 0, shsize, 2, 0].each_with_index { |v, i| put.call(28 + word * 3 + i * 2, v, 2) }
  at = header + shsize
  [[4, 19, 4], [8, 2, word], [8 + word * 2, 512, word], [8 + word * 3, values.length * word, word],
   [16 + word * 4, word, word], [16 + word * 5, word, word]].each { |offset, value, width| put.call(at + offset, value, width) }
  values.each_with_index { |value, i| put.call(512 + i * word, value, word) }
  [bytes, put, header + shsize]
end
[4, 8].each do |word|
  [false, true].each do |big|
    maximum = (1 << (word * 8)) - 1
    { mixed: [0x1002, 3 | (1 << (word * 8 - 1)), 1, 0x2000, maximum],
      high: [1 << (word * 8 - 1)], last_word: [maximum - word + 1], empty: [] }.each do |name, values|
      bytes, = relr_image(word, big, values)
      File.binwrite(File.join(directory, "wire-relr-#{word * 8}-#{big ? 'be' : 'le'}-#{name}.elf"), bytes)
    end
    { no_base: [3], base_overflow: [maximum - word + 1, 3], pointer_overflow: [maximum - 1],
      bitmap_overflow: [maximum - word * 2 + 1, 5], later_base_overflow: [maximum - word * 2 + 1, 3, 3] }.each do |name, values|
      bytes, = relr_image(word, big, values)
      File.binwrite(File.join(directory, "bad-relr-#{word * 8}-#{big ? 'be' : 'le'}-#{name}.elf"), bytes)
    end
  end
end
{ link: [40, 1, 4], target: [44, 1, 4], width: [56, 16, 8], partial: [32, 7, 8], compressed: [8, 0x802, 8] }.each do |name, (offset, value, width)|
  bytes, put, section = relr_image(8, false, [0])
  put.call(section + offset, value, width)
  File.binwrite(File.join(directory, "bad-relr-#{name}.elf"), bytes)
end
bytes, = relr_image(8, false, [0] + [0xffffffffffffffff] * 20000)
File.binwrite(File.join(directory, 'bad-relr-expansion.elf'), bytes)
