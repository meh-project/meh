require 'json'
directory = ARGV.fetch(0)
[4, 8].each do |word|
  [false, true].each do |big|
    %w[both section program].each do |view|
      bytes = "\0".b * 1024
      put = lambda do |at, value, width|
        bytes[at, width] = [value].pack({ 1 => 'C', 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }.fetch(width))
      end
      header = word == 4 ? 52 : 64; phsize = word == 4 ? 32 : 56; shsize = word == 4 ? 40 : 64
      base = 1 << (word * 8 - 1); maximum = (1 << (word * 8)) - 1
      ph = header; sh = view == 'program' ? 0 : header + phsize * 2
      bytes[0, 7] = [127, 69, 76, 70, word / 4, big ? 2 : 1, 1].pack('C*')
      put.call(16, 3, 2); put.call(18, word == 4 ? 3 : 62, 2); put.call(20, 1, 4)
      put.call(24 + word, ph, word); put.call(24 + word * 2, sh, word)
      [header, phsize, view == 'section' ? 1 : 2, shsize, sh == 0 ? 0 : 3, 0].each_with_index { |v, i| put.call(28 + word * 3 + i * 2, v, 2) }
      pool = "\0"; names = {}
      %w[libone.so libtwo.so fixture.so before after aux filter audit].each { |name| names[name] = pool.bytesize; pool << name << "\0" }
      bytes[512, pool.bytesize] = pool
      entries = [[1, names['libone.so']], [1, names['libtwo.so']], [14, names['fixture.so']], [15, names['before']],
        [29, names['after']], [0x7ffffffd, names['aux']], [0x7fffffff, names['filter']], [0x6ffffefc, names['audit']],
        [5, base + 512], [10, pool.bytesize], [maximum, maximum], [0, maximum], [0x70000000, 19]]
      entries.each_with_index do |(tag, value), i|
        put.call(640 + i * word * 2, tag, word); put.call(640 + i * word * 2 + word, value, word)
      end
      size = entries.length * word * 2
      if ph != 0
        programs = [[1, 4, 0, base, maximum, 1024, 1024, 1]]
        programs << [2, 6, 640, base + 640, 0, size, size, word] unless view == 'section'
        programs.each_with_index do |values, i|
          at = ph + i * phsize
          offsets = word == 4 ? [0, 24, 4, 8, 12, 16, 20, 28] : [0, 4, 8, 16, 24, 32, 40, 48]
          widths = [4, 4, word, word, word, word, word, word]
          values.each_with_index { |v, j| put.call(at + offsets[j], v, widths[j]) }
        end
      end
      if sh != 0
        [[1, 3, 2, base + 512, 512, pool.bytesize, 0, 0], [2, 6, 3, base + 640, 640, size, 1, word * 2]].each do |index, kind, flags, address, offset, length, link, entry|
          at = sh + index * shsize
          [[4, kind, 4], [8, flags, word], [8 + word, address, word], [8 + word * 2, offset, word],
           [8 + word * 3, length, word], [8 + word * 4, link, 4], [16 + word * 4, word, word],
           [16 + word * 5, entry, word]].each { |field, value, width| put.call(at + field, value, width) }
        end
      end
      path = File.join(directory, "wire-dynamic-#{word * 8}-#{big ? 'be' : 'le'}-#{view}.elf")
      File.binwrite(path, bytes)
      # LLVM's dynamic printer does not yet resolve GNU audit string tags.
      # Keep the independent fixture's declared name for that operand.
      File.write(path + '.strings.json', JSON.generate({ 7 => 'audit' }))
      next unless word == 8 && !big && view == 'both'
      original = bytes.dup
      { dynamic_terminator: [640 + 11 * 16, 2, 8], dynamic_address: [640 + 8 * 16 + 8, maximum, 8],
        dynamic_size: [640 + 9 * 16 + 8, 1025, 8], dynamic_operand: [648, pool.bytesize, 8],
        dynamic_empty_pool: [640 + 9 * 16 + 8, 0, 8], dynamic_framing: [512, 1, 1],
        dynamic_end_framing: [512 + pool.bytesize - 1, 1, 1], dynamic_conflict_address: [640 + 10 * 16, 5, 8],
        dynamic_conflict_size: [640 + 10 * 16, 10, 8], dynamic_strings_link: [sh + shsize * 2 + 40, 3, 4],
        dynamic_strings_type: [sh + shsize + 4, 1, 4], dynamic_views: [ph + phsize + 32, size - 16, 8],
        dynamic_entry: [sh + shsize * 2 + 56, 15, 8], dynamic_missing_size: [640 + 9 * 16, 0x70000000, 8],
        dynamic_missing_address: [640 + 8 * 16, 0x70000000, 8] }.each do |name, (at, value, width)|
        bytes = original.dup; put.call(at, value, width)
        File.binwrite(File.join(directory, "bad-#{name}.elf"), bytes)
      end
    end
  end
end
