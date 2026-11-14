# Independent ELF64 check for the default-priority constructor table and pointer.
object = File.binread(ARGV.fetch(0))
raise 'not ELF64' unless object[0, 7] == "\x7fELF\x02\x01\x01"
offset = object[40, 8].unpack1('Q<')
count, names = object[60, 4].unpack('v2')
sections = count.times.map { |i| object[offset + 64 * i, 64].unpack('V2Q<4V2Q<2') }
strings = sections.fetch(names)
strings = object[strings[4], strings[5]]
index = sections.index { |s| strings[s[0]..].split("\0", 2).first == '.init_array' }
raise 'missing constructor table' unless index
table = sections.fetch(index)
raise 'constructor table metadata' unless table[1] == 14 && table[2] == 3 &&
                                           table[5] == 8 && table[8] == 8 && table[9] == 8
relocations = sections.select { |s| s[1] == 4 && s[7] == index }
raise 'constructor pointer relocation count' unless relocations.size == 1 && relocations[0][5] == 24
rela = relocations[0]
at, info, addend = object[rela[4], 24].unpack('Q<2q<')
raise 'constructor pointer relocation' unless at == 0 && info & 0xffffffff == 1
symbols = sections.fetch(rela[6])
symbol = object[symbols[4] + (info >> 32) * 24, 24].unpack('VCCvQ<2')
target = sections.fetch(symbol[3])
address = symbol[4] + addend
raise 'constructor pointer must reference executable code' unless target[2] & 6 == 6 &&
                                                                 address >= 0 && address < target[5]
puts 'Global constructor ELF metadata and relocation pass'
