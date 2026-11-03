require 'json'
image, expected_path, inspection = ARGV
bytes = File.binread(image); rows = []; relocations = {}; names = {}; padding = {}
json = JSON.parse(File.read(image + '.json')).fetch(0)
columns = lambda do |fields, keys|
  keys.split.map { |key| fields.fetch(key) }
end
File.foreach(inspection) do |line|
  fields = line.scan(/([a-z][a-z-]*)=(.*?)(?= [a-z][a-z-]*=|$)/).to_h
  case line
  when /^ELF /
    fields['abi-version'] = fields.fetch('abi-version').to_i.to_s
    @header = fields
  when /^identification:/
    raise 'identification differs' unless fields.fetch('hex') == bytes.byteslice(0, 16).unpack('H*')[0]
  when /^elf-tables:/
    h = @header
    rows << ['H', *columns.call(h, 'bits encoding os-abi abi-version type machine version entry flags'),
      *columns.call(fields, 'header-size program-offset program-entry-size program-count-encoded section-offset section-entry-size section-count-encoded names-encoded names programs sections')].join(' ')
  when /^elf-program:/
    rows << ['P', *columns.call(fields, 'index header-offset type flags file-offset address physical file memory align interpreter')].join(' ')
    if fields.fetch('kind') != 'unknown'
      type = json.fetch('ProgramHeaders').fetch(fields.fetch('index').to_i).fetch('ProgramHeader').fetch('Type').fetch('Name')
      raise 'program kind differs' unless fields.fetch('kind') == type.sub(/^PT_/, '')
    end
  when /^elf-section:/
    rows << ['S', *columns.call(fields, 'index header-offset name-offset name type flags address file-offset size link info align entry-size')].join(' ')
    if fields.fetch('kind') != 'unknown'
      type = json.fetch('Sections').fetch(fields.fetch('index').to_i).fetch('Section').fetch('Type').fetch('Name')
      raise 'section kind differs' unless fields.fetch('kind') == type.sub(/^SHT_/, '')
    end
  when /^elf-symbol-table:/
    rows << ['T', *columns.call(fields, 'section strings-section index-section locals dynamic symbols file-offset size entry-size dynamic-table')].join(' ')
  when /^elf-symbol:/
    names[[fields.fetch('table'), fields.fetch('index')]] = fields.fetch('name')
    rows << ['Y', *columns.call(fields, 'index file-offset name-offset name value size info other section-encoded section')].join(' ')
  when /^elf-symbol-index:/
    rows << ['X', *columns.call(fields, 'index section')].join(' ')
  when /^elf-relocation-table:/
    relocations[fields.fetch('index')] = fields.fetch('symbol-table')
    rows << ['Q', *columns.call(fields, 'section symbols-section target-section encoding relocations file-offset size entry-size symbol-table')].join(' ')
  when /^elf-relr-word:/
    rows << ['W', *columns.call(fields, 'file-offset value first count')].join(' ')
  when /^elf-relocation:/
    rows << ['R', *columns.call(fields, 'file-offset offset info symbol-index type has-addend addend relative')].join(' ')
    if fields.fetch('relative') == 'true'
      raise 'RELR has a symbol name' unless fields.fetch('symbol').empty?
    else
      key = [relocations.fetch(fields.fetch('table')), fields.fetch('symbol-index')]
      name = key == ['-1', '0'] ? '' : names.fetch(key)
      raise 'relocation symbol name differs' unless fields.fetch('symbol') == name
    end
  when /^elf-dynamic-table:/
    rows << ['D', *columns.call(fields, 'section program file-offset size entry-size entry-count strings-section strings-offset strings-size padding-offset padding-size entries')].join(' ')
    padding[fields.fetch('index')] = [fields.fetch('padding-offset').to_i, fields.fetch('padding-size').to_i]
  when /^elf-dynamic:/
    rows << ['E', *columns.call(fields, 'file-offset tag tag-bits value string')].join(' ')
  when /^elf-dynamic-padding:/
    offset, size = padding.fetch(fields.fetch('table'))
    raise 'dynamic padding differs' unless fields.fetch('hex') == bytes.byteslice(offset, size).unpack('H*')[0]
  when /^elf-relocation-view:/
    rows << ['V', *columns.call(fields, 'dynamic-table tag address file-offset size table first count first-packed packed-count')].join(' ')
  else
    raise "unexpected inspection row: #{line}"
  end
end
expected = File.readlines(expected_path).map(&:chomp)
raise "ELF mob output differs for #{image}\n#{(expected - rows).inspect}\n#{(rows - expected).inspect}" unless rows == expected
