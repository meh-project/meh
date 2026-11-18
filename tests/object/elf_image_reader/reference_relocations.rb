# LLVM supplies decoded records. Dynamic ranges select unchanged records from
# the original section-backed fixture, avoiding LLVM's malformed dynamic JSON.
class ELFRelocationReference
  def initialize(image, source, bytes, symbols)
    @image, @source, @bytes, @symbols = image, source, bytes, symbols
    header = image.fetch('ElfHeader')
    @word = number(header.fetch('Ident').fetch('Class')) * 4
    @big = number(header.fetch('Ident').fetch('DataEncoding')) == 2
    @machine = number(header.fetch('Machine'))
    @tables = native_tables(image, true)
    @views = []
  end

  def number(value)
    value.is_a?(Hash) ? value.fetch('Value') : value
  end

  def file_offset(address, size)
    load = @image.fetch('ProgramHeaders').map { |p| p.fetch('ProgramHeader') }.find do |p|
      number(p.fetch('Type')) == 1 && address >= p.fetch('VirtualAddress') &&
        address - p.fetch('VirtualAddress') + size <= p.fetch('FileSize')
    end
    raise 'reference range has no LOAD mapping' unless load
    load.fetch('Offset') + address - load.fetch('VirtualAddress')
  end

  def word(at)
    @bytes.byteslice(at, @word).unpack(@word == 4 ? (@big ? 'N' : 'V') : (@big ? 'Q>' : 'Q<'))[0]
  end

  def native_tables(image, current)
    image.fetch('Sections').map do |entry|
      section = entry.fetch('Section'); kind = number(section.fetch('Type'))
      next unless [4, 9, 19].include?(kind)
      group = image.fetch('Relocations').find { |g| g.fetch('SectionIndex') == section.fetch('Index') }
      records = group ? group.fetch('Relocs') : []
      packed = []; rows = []
      if kind == 19
        first = 0
        (section.fetch('Size') / @word).times do |i|
          at = section.fetch('Offset') + i * @word; value = word(at)
          count = value.even? ? 1 : (value >> 1).to_s(2).count('1')
          packed << [at, value, first, count]
          count.times { |j| rows << [at, records.fetch(first + j).fetch('Relocation').fetch('Offset'), 0, -1, -1, false, 0, true] }
          first += count
        end
        raise 'LLVM RELR expansion count differs' unless first == records.length
      else
        records.each_with_index do |record, i|
          r = record.fetch('Relocation'); symbol = number(r.fetch('Symbol')); type = number(r.fetch('Type'))
          info = (symbol << (@word == 4 ? 8 : 32)) | type
          info = symbol | ([type].pack('N').unpack('V')[0] << 32) if @word == 8 && @machine == 8 && !@big
          addend = r.fetch('Addend', 0); addend -= 1 << 64 if addend >= 1 << 63
          addend -= 1 << 32 if @word == 4 && addend >= 1 << 31
          rows << [section.fetch('Offset') + i * section.fetch('EntrySize'), r.fetch('Offset'), info, symbol, type, kind == 4, addend, false]
        end
      end
      symbol_table = current && kind != 19 ? @symbols.index { |s| s[:section] == section.fetch('Link') } : -1
      symbol_table = -1 if symbol_table.nil? && section.fetch('Link').zero? && rows.all? { |r| r[3].zero? }
      raise 'reference symbol table is missing' if symbol_table.nil?
      { section: section.fetch('Index'), symbols: kind == 19 ? -1 : section.fetch('Link'), target: section.fetch('Info'),
        kind: kind, offset: section.fetch('Offset'), size: section.fetch('Size'), entry: section.fetch('EntrySize'),
        symbol_table: symbol_table, records: rows, packed: packed }
    end.compact
  end

  def build
    dynamic = @image.fetch('DynamicSection', [])
    values = dynamic.to_h { |entry| [entry.fetch('Tag'), entry.fetch('Value')] }
    symbol_table = -1
    if values.key?(6)
      offset = file_offset(values.fetch(6), 1)
      symbol_table = @symbols.index { |s| s[:offset] == offset }
      raise 'reference dynamic symbol table is missing' if symbol_table.nil?
    end
    [[17, 18, 19, 9], [7, 8, 9, 4], [36, 35, 37, 19]].each do |pointer, size, entry, kind|
      next if values.fetch(size, 0) == 0
      range(pointer, values.fetch(pointer), values.fetch(size), values.fetch(entry), kind, kind == 19 ? -1 : symbol_table)
    end
    if values.fetch(2, 0) > 0
      kind = values.fetch(20) == 7 ? 4 : 9
      entry = values.fetch(kind == 4 ? 9 : 19, @word * (kind == 4 ? 3 : 2))
      range(23, values.fetch(23), values.fetch(2), entry, kind, symbol_table)
    end
    rows = @tables.flat_map do |table|
      [['Q', table[:section], table[:symbols], table[:target], table[:kind], table[:records].length,
        table[:offset], table[:size], table[:entry], table[:symbol_table]].join(' ')] +
        table[:packed].map { |row| ['W', *row].join(' ') } + table[:records].map { |row| ['R', *row].join(' ') }
    end
    [rows, @views.map { |row| ['V', *row].join(' ') }]
  end

  def range(tag, address, size, entry, kind, symbol_table)
    offset = file_offset(address, size)
    index = @tables.index { |t| t[:kind] == kind && t[:entry] == entry && offset >= t[:offset] && offset + size <= t[:offset] + t[:size] }
    unless index
      @oracle ||= native_tables(@source, false)
      candidates = @oracle.select { |t| t[:kind] == kind && t[:entry] == entry }
      records = candidates.flat_map { |t| t[:records] }.select { |r| r[0] >= offset && r[0] < offset + size }.sort_by { |r| [r[0], r[1]] }
      packed = candidates.flat_map { |t| t[:packed] }.select { |p| p[0] >= offset && p[0] < offset + size }.sort_by(&:first)
      count = kind == 19 ? packed.length : records.length
      raise 'dynamic oracle does not cover every encoded record' unless count == size / entry
      first = 0
      packed = packed.map { |at, value, _, n| row = [at, value, first, n]; first += n; row }
      index = @tables.length
      @tables << { section: -1, symbols: symbol_table < 0 ? -1 : @symbols.fetch(symbol_table)[:section], target: 0,
        kind: kind, offset: offset, size: size, entry: entry, symbol_table: symbol_table, records: records, packed: packed }
    end
    table = @tables.fetch(index); packed_first = 0; packed_count = 0
    if kind == 19
      packed_first = (offset - table[:offset]) / entry; packed_count = size / entry
      first = table[:packed].fetch(packed_first)[2]
      last = table[:packed].fetch(packed_first + packed_count - 1)
      count = last[2] + last[3] - first
    else
      first = (offset - table[:offset]) / entry; count = size / entry
    end
    @views << [0, tag, address, offset, size, index, first, count, packed_first, packed_count]
  end
end
