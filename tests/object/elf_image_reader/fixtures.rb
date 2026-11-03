directory = ARGV.fetch(0)
[4, 8].each do |word|
  [false, true].each do |big|
    [false, true].each do |extended|
      bytes = "\0".b * 644
      put = lambda do |at, value, width|
        format = { 1 => 'C', 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }.fetch(width)
        bytes[at, width] = [value].pack(format)
      end
      header = word == 4 ? 52 : 64; phsize = word == 4 ? 32 : 56; shsize = word == 4 ? 40 : 64
      ph = header; sh = ph + 2 * phsize; maximum = (1 << (word * 8)) - 1
      bytes[0, 16] = [127, 69, 76, 70, word / 4, big ? 2 : 1, 1, 9, 4, 1, 2, 3, 4, 5, 6, 7].pack('C*')
      put.call(16, 2, 2); put.call(18, word == 4 ? 3 : 62, 2); put.call(20, 1, 4)
      put.call(24, maximum, word); put.call(24 + word, ph, word); put.call(24 + word * 2, sh, word)
      at = 24 + word * 3
      put.call(at, 0xffffffff, 4)
      [header, phsize, extended ? 0xffff : 2, shsize, extended ? 0 : 4, extended ? 0xffff : 1].each_with_index { |v, i| put.call(at + 4 + i * 2, v, 2) }
      2.times do |i|
        at = ph + i * phsize; put.call(at, i == 0 ? 1 : 0, 4)
        flags = i == 0 ? 0xf0000005 : 0xffffffff
        start = at + 4
        if word == 8
          put.call(start, flags, 4); start += 4
        end
        values = i == 0 ? [640, maximum - 255, maximum, 4, 4] : [maximum] * 5
        values.each_with_index { |v, j| put.call(start + j * word, v, word) }
        put.call(at + 24, flags, 4) if word == 4
        put.call(at + phsize - word, i == 0 ? 16 : maximum, word)
      end
      names = "\0.names\0.text\0.bss\0"; bytes[512, names.bytesize] = names
      sections = [
        [0, 0, 0, 0, 0, extended ? 4 : 0, extended ? 1 : 0, extended ? 2 : 0, 0, 0],
        [1, 3, 0, 0, 512, names.bytesize, 0, 0, 1, 0],
        [8, 1, (1 << (word * 8 - 1)) | 6, maximum - 255, 640, 4, 0, 0, 4, 0],
        [14, 8, 3, maximum - 7, maximum, 8, 0, 0, 8, maximum]
      ]
      sections.each_with_index do |values, i|
        at = sh + i * shsize
        offsets = [0, 4, 8, 8 + word, 8 + word * 2, 8 + word * 3, 8 + word * 4, 12 + word * 4, 16 + word * 4, 16 + word * 5]
        widths = [4, 4, word, word, word, word, 4, 4, word, word]
        values.each_with_index { |v, j| put.call(at + offsets[j], v, widths[j]) }
      end
      name = "wire-#{word * 8}-#{big ? 'be' : 'le'}-#{extended ? 'extended' : 'ordinary'}.elf"
      File.binwrite(File.join(directory, name), bytes)
      unless extended
        original_fixture = bytes.dup
        start = ph + (word == 8 ? 8 : 4)
        put.call(start, maximum, word); put.call(start + word * 3, 0, word)
        put.call(ph + phsize - word, 1, word)
        put.call(sh + shsize * 2 + 8 + word * 2, maximum, word)
        put.call(sh + shsize * 2 + 8 + word * 3, 0, word)
        File.binwrite(File.join(directory, "wire-empty-extents-#{word * 8}-#{big ? 'be' : 'le'}.elf"), bytes)
        bytes = original_fixture
      end
      next unless word == 8 && !big && !extended
      # Offsets are independent wire-format fields, not reader implementation.
      mutations = {
        magic: [0, 0, 4], class: [4, 3, 1], endian: [5, 0, 1], ident_version: [6, 0, 1],
        version: [20, 0, 4], header_size: [52, 63, 2], header_extent: [52, 645, 2],
        program_offset: [32, maximum, 8], section_offset: [40, maximum, 8],
        program_width: [54, 55, 2], section_width: [58, 63, 2], program_count: [56, 100, 2],
        section_count: [60, 100, 2], name_index: [62, 4, 2], null_type: [sh + 4, 1, 4],
        section_file: [sh + shsize * 2 + 24, 645, 8], section_size: [sh + shsize * 2 + 32, 645, 8],
        section_align: [sh + shsize * 2 + 48, 3, 8], section_overlap: [sh + shsize * 2 + 24, 516, 8],
        section_reuse: [sh + shsize * 2 + 24, 512, 8], section_address: [sh + shsize * 2 + 16, maximum - 1, 8],
        names_type: [sh + shsize + 4, 1, 4], names_compressed: [sh + shsize + 8, 0x800, 8],
        names_empty: [sh + shsize + 32, 0, 8], name_offset: [sh + shsize * 2, names.bytesize, 4],
        name_framing: [512, 1, 1], name_end: [512 + names.bytesize - 1, 1, 1],
        program_file: [ph + 8, 645, 8], program_size: [ph + 32, 645, 8], program_memory: [ph + 40, 3, 8],
        program_align: [ph + 48, 3, 8], program_congruence: [ph + 48, 512, 8], program_address: [ph + 16, maximum - 1, 8],
        extended_section_count: [60, 0, 2], extended_program_count: [56, 0xffff, 2],
        extended_name_index: [62, 0xffff, 2], missing_section_table: [40, 0, 8]
      }
      original = bytes.dup
      mutations.each do |key, (position, value, width)|
        bytes = original.dup; put.call(position, value, width)
        File.binwrite(File.join(directory, "bad-#{key}.elf"), bytes)
      end
      File.binwrite(File.join(directory, 'bad-truncated.elf'), original.byteslice(0, 63))
    end
  end
end
# A header-only ELF has no table records and can use an exact zero record bound.
bytes = "\0".b * 64; bytes[0, 7] = [127, 69, 76, 70, 2, 1, 1].pack('C*')
bytes[20, 4] = [1].pack('V'); bytes[52, 2] = [64].pack('v')
File.binwrite(File.join(directory, 'wire-empty.elf'), bytes)
