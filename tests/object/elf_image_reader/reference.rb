require 'json'
require_relative 'reference_relocations'

reference, image_path = ARGV
image = JSON.parse(File.read(reference)).fetch(0)
h = image.fetch('ElfHeader'); ident = h.fetch('Ident')
programs = image.fetch('ProgramHeaders'); sections = image.fetch('Sections')
number = lambda do |v|
  v.is_a?(Hash) ? v.fetch('Value') : (v.is_a?(String) ? v.to_i : v)
end
encoded = ->(name) { h.fetch(name).to_i }
name_index = encoded.call('StringTableSectionIndex')
name_index = sections.fetch(0).fetch('Section').fetch('Link') if name_index == 65535
type = h.fetch('Type')[/0x([a-f0-9]+)/, 1].to_i(16)
puts ['H', number.call(ident.fetch('Class')) * 32, number.call(ident.fetch('DataEncoding')),
  number.call(ident.fetch('OS/ABI')), ident.fetch('ABIVersion'), type, number.call(h.fetch('Machine')),
  h.fetch('Version'), h.fetch('Entry'), number.call(h.fetch('Flags')), h.fetch('HeaderSize'),
  h.fetch('ProgramHeaderOffset'), h.fetch('ProgramHeaderEntrySize'), encoded.call('ProgramHeaderCount'),
  h.fetch('SectionHeaderOffset'), h.fetch('SectionHeaderEntrySize'), encoded.call('SectionHeaderCount'),
  encoded.call('StringTableSectionIndex'), name_index, programs.length, sections.length].join(' ')
bytes = File.binread(image_path)
programs.each_with_index do |entry, i|
  p = entry.fetch('ProgramHeader')
  interpreter = ''
  if number.call(p.fetch('Type')) == 3
    interpreter = bytes.byteslice(p.fetch('Offset'), p.fetch('FileSize')).split("\0", 2)[0]
  end
  puts ['P', i, h.fetch('ProgramHeaderOffset') + i * h.fetch('ProgramHeaderEntrySize'), number.call(p.fetch('Type')),
    number.call(p.fetch('Flags')), p.fetch('Offset'), p.fetch('VirtualAddress'), p.fetch('PhysicalAddress'),
    p.fetch('FileSize'), p.fetch('MemSize'), p.fetch('Alignment'), interpreter].join(' ')
end
sections.each_with_index do |entry, i|
  s = entry.fetch('Section')
  puts ['S', i, h.fetch('SectionHeaderOffset') + i * h.fetch('SectionHeaderEntrySize'), number.call(s.fetch('Name')),
    s.fetch('Name').fetch('Name'), number.call(s.fetch('Type')), number.call(s.fetch('Flags')), s.fetch('Address'),
    s.fetch('Offset'), s.fetch('Size'), s.fetch('Link'), s.fetch('Info'), s.fetch('AddressAlignment'), s.fetch('EntrySize')].join(' ')
end
read_number = lambda do |offset, width|
  formats = number.call(ident.fetch('DataEncoding')) == 1 ? { 2 => 'v', 4 => 'V', 8 => 'Q<' } : { 2 => 'n', 4 => 'N', 8 => 'Q>' }
  bytes.byteslice(offset, width).unpack(formats.fetch(width))[0]
end
symbol_tables = []
emit_symbols = lambda do |section, index, symbols, extended, local_count, dynamic, dynamic_table|
  symbol_tables << { section: index, offset: section.fetch('Offset') }
  extended_index = extended ? extended.fetch('Section').fetch('Index') : -1
  puts ['T', index, section.fetch('Link'), extended_index, local_count, dynamic, symbols.length,
    section.fetch('Offset'), section.fetch('Size'), section.fetch('EntrySize'), dynamic_table].join(' ')
  symbols.each_with_index do |record, i|
    s = record.fetch('Symbol'); offset = section.fetch('Offset') + i * section.fetch('EntrySize')
    encoded_index = read_number.call(offset + (number.call(ident.fetch('Class')) == 1 ? 14 : 6), 2)
    name_offset = number.call(s.fetch('Name')); name = name_offset == 0 ? '' : s.fetch('Name').fetch('Name')
    info = (number.call(s.fetch('Binding')) << 4) | number.call(s.fetch('Type'))
    puts ['Y', i, offset, name_offset, name, s.fetch('Value'), s.fetch('Size'), info, number.call(s.fetch('Other')),
      encoded_index, number.call(s.fetch('Section'))].join(' ')
  end
  if extended
    s = extended.fetch('Section')
    (s.fetch('Size') / s.fetch('EntrySize')).times do |i|
      puts ['X', i, read_number.call(s.fetch('Offset') + i * s.fetch('EntrySize'), 4)].join(' ')
    end
  end
end
sections.each_with_index do |entry, index|
  section = entry.fetch('Section'); kind = number.call(section.fetch('Type'))
  next unless [2, 11].include?(kind)
  extended = sections.find do |candidate|
    s = candidate.fetch('Section')
    number.call(s.fetch('Type')) == 18 && s.fetch('Link') == index
  end
  emit_symbols.call(section, index, image.fetch(kind == 2 ? 'Symbols' : 'DynamicSymbols'), extended, section.fetch('Info'), kind == 11, -1)
end
recovered_symbols = image.fetch('DynamicSymbols')
has_dynamic_symbols = image.fetch('DynamicSection', []).any? { |r| r.fetch('Tag') == 6 }
if sections.empty? && has_dynamic_symbols && recovered_symbols.empty? && File.exist?(image_path + '.symbols.json')
  recovered_symbols = JSON.parse(File.read(image_path + '.symbols.json'))
end
if sections.empty? && has_dynamic_symbols && !recovered_symbols.empty?
  records = recovered_symbols; dynamic = image.fetch('DynamicSection')
  address = dynamic.find { |r| r.fetch('Tag') == 6 }.fetch('Value')
  entry = dynamic.find { |r| r.fetch('Tag') == 11 }.fetch('Value')
  size = records.length * entry
  load = programs.map { |p| p.fetch('ProgramHeader') }.find do |p|
    number.call(p.fetch('Type')) == 1 && address >= p.fetch('VirtualAddress') && address - p.fetch('VirtualAddress') + size <= p.fetch('FileSize')
  end
  offset = load.fetch('Offset') + address - load.fetch('VirtualAddress')
  local_count = records.index { |r| number.call(r.fetch('Symbol').fetch('Binding')) != 0 } || records.length
  emit_symbols.call({ 'Offset' => offset, 'Size' => size, 'EntrySize' => entry, 'Link' => -1 }, -1, records, nil, local_count, true, 0)
end
source = File.exist?(image_path + '.source.json') ? JSON.parse(File.read(image_path + '.source.json')).fetch(0) : image
relocations, relocation_views = ELFRelocationReference.new(image, source, bytes, symbol_tables).build
puts relocations
tables = sections.map do |entry|
  s = entry.fetch('Section'); next unless number.call(s.fetch('Type')) == 6
  { section: s.fetch('Index'), program: -1, offset: s.fetch('Offset'), size: s.fetch('Size'), entry: s.fetch('EntrySize'), strings: s.fetch('Link') }
end.compact
word = number.call(ident.fetch('Class')) * 4
programs.each_with_index do |entry, index|
  p = entry.fetch('ProgramHeader'); next unless number.call(p.fetch('Type')) == 2
  table = tables.find { |candidate| candidate[:offset] == p.fetch('Offset') }
  unless table
    table = { section: -1, offset: p.fetch('Offset'), size: p.fetch('FileSize'), entry: word * 2, strings: -1 }
    tables << table
  end
  table[:program] = index
end
tables.each do |table|
  records = image.fetch('DynamicSection')
  terminator = records.index { |r| r.fetch('Tag') == 0 }
  records = records.take(terminator + 1)
  string_address = records.find { |r| r.fetch('Tag') == 5 }
  string_size = records.find { |r| r.fetch('Tag') == 10 }
  strings = table[:strings] > 0 ? sections.fetch(table[:strings]).fetch('Section') : nil
  offset = strings ? strings.fetch('Offset') : 0
  size = string_size ? string_size.fetch('Value') : (strings ? strings.fetch('Size') : 0)
  if string_address && table[:program] >= 0
    address = string_address.fetch('Value')
    load = programs.map { |p| p.fetch('ProgramHeader') }.find do |p|
      number.call(p.fetch('Type')) == 1 && address >= p.fetch('VirtualAddress') &&
        address - p.fetch('VirtualAddress') + size <= p.fetch('FileSize')
    end
    offset = load.fetch('Offset') + address - load.fetch('VirtualAddress')
  end
  padding = table[:offset] + records.length * table[:entry]
  puts ['D', table[:section], table[:program], table[:offset], table[:size], table[:entry], table[:size] / table[:entry],
    strings ? table[:strings] : -1, offset, size, padding, table[:size] - records.length * table[:entry], records.length].join(' ')
  records.each_with_index do |r, index|
    bits = r.fetch('Tag') & ((1 << (word * 8)) - 1)
    tag = bits >= 1 << (word * 8 - 1) ? bits - (1 << (word * 8)) : bits
    name = r['Name'] || r['Library'] || (r['Path'] && r['Path'].join(':'))
    if name.nil? && File.exist?(image_path + '.strings.json')
      name = JSON.parse(File.read(image_path + '.strings.json'))[index.to_s]
    end
    puts ['E', table[:offset] + index * table[:entry], tag, bits, r.fetch('Value'), name || ''].join(' ')
  end
end
puts relocation_views
