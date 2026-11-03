reference, dies_reference, inspection, api = ARGV
# Apple's dumper labels dsymutil's type_type_flags extension (5) type_flags.
types = {'DW_ATOM_die_offset'=>1,'DW_ATOM_cu_offset'=>2,'DW_ATOM_die_tag'=>3,'DW_ATOM_type_flags'=>5,'DW_ATOM_type_type_flags'=>5,'DW_ATOM_qual_name_hash'=>6}
forms = {'DW_FORM_data1'=>11,'DW_FORM_data2'=>5,'DW_FORM_data4'=>6,'DW_FORM_data8'=>7,'DW_FORM_flag'=>12,'DW_FORM_flag_present'=>25,'DW_FORM_ref1'=>17,'DW_FORM_ref2'=>18,'DW_FORM_ref4'=>19,'DW_FORM_ref8'=>20}
dies = {}
File.foreach(dies_reference) do |line|
  v = line.split
  dies[v[3].to_i] = [v[1],v[2],v[4]] if v[0] == 'D'
end
tables = []; table = nil; atom = nil; bucket = nil; hash = nil; name = nil; row = nil
File.foreach(reference) do |line|
  if (m = line.match(/^\.(apple_\w+) contents:/))
    table = {name:m[1], fields:{}, atoms:[], buckets:{}, hashes:[]}; tables << table
    atom = nil; bucket = nil; hash = nil; name = nil; row = nil
  elsif table && (m = line.match(/^\s+(Magic|Version|Hash function|Bucket count|Hashes count|HeaderData length): (0x[0-9a-f]+|\d+)/))
    table[:fields][m[1]] = Integer(m[2])
  elsif table && (m = line.match(/^(DIE offset base|Size of each hash data entry): (\d+)/))
    table[:fields][m[1]] = m[2].to_i
  elsif table && (m = line.match(/^  Atom (\d+) \{/))
    atom = {}; table[:atoms][m[1].to_i] = atom
  elsif atom && (m = line.match(/^    Type: (\S+)/))
    atom[:type] = types.fetch(m[1])
  elsif atom && (m = line.match(/^    Form: (\S+)/))
    atom[:form] = forms.fetch(m[1])
  elsif table && (m = line.match(/^Bucket (\d+) \[/))
    bucket = m[1].to_i; table[:buckets][bucket] = 0xffffffff
  elsif table && (m = line.match(/^  Hash 0x([0-9a-f]+) \[/))
    index = table[:hashes].length
    table[:buckets][bucket] = index if table[:buckets][bucket] == 0xffffffff
    hash = {value:m[1].to_i(16), names:[]}; table[:hashes] << hash
  elsif hash && (m = line.match(/^    Name@0x([0-9a-f]+) \{/))
    name = {offset:m[1].to_i(16), rows:[]}; hash[:names] << name
  elsif name && (m = line.match(/^      String: 0x([0-9a-f]+) "(.*)"/))
    name[:string] = m[1].to_i(16); name[:text] = m[2].unpack1('H*')
  elsif name && (m = line.match(/^      Data (\d+) \[/))
    row = []; name[:rows][m[1].to_i] = row
  elsif row && (m = line.match(/^        Atom\[(\d+)\]: 0x([0-9a-f]+)/))
    row[m[1].to_i] = m[2].to_i(16)
  end
end
expected = []
tables.each do |t|
  f = t[:fields]; next if f.empty?
  name = t[:name]
  expected << "H #{name} #{['Magic','Version','Hash function','Bucket count','Hashes count','HeaderData length','DIE offset base','Size of each hash data entry'].map { |k| f.fetch(k) }.join(' ')}\n"
  t[:atoms].each_with_index { |a,i| expected << "A #{name} #{i} #{a.fetch(:type)} #{a.fetch(:form)}\n" }
  f['Bucket count'].times { |i| expected << "B #{name} #{i} #{t[:buckets].fetch(i)}\n" }
  abort 'reference hash count differs' unless t[:hashes].length == f['Hashes count']
  t[:hashes].each_with_index do |h,i|
    expected << "X #{name} #{i} #{h[:value]} #{h[:names].first.fetch(:offset)}\n"
    h[:names].each_with_index do |n,j|
      expected << "N #{name} #{i} #{j} #{n[:offset]} #{n[:string]} #{n[:text]} #{n[:rows].length}\n"
      n[:rows].each_with_index do |values,k|
        abort 'missing reference atoms' unless values.length == t[:atoms].length && values.none?(&:nil?)
        values.each_with_index { |v,l| expected << "V #{name} #{i} #{j} #{k} #{l} #{v}\n" }
        column = t[:atoms].index { |a| a[:type] == 1 }
        if column
          offset = values[column]; offset += f['DIE offset base'] if (17..20).include?(t[:atoms][column][:form])
          target = dies.fetch(offset)
          expected << "E #{name} #{i} #{j} #{k} #{offset} #{target[0]} #{target[1]}\n"
        end
      end
    end
  end
end
if api
  actual = File.readlines(inspection)
else
  actual = []; names = {}; entries = []
  File.foreach(inspection) do |line|
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    if line.start_with?('dwarf-apple-table: ')
      names[v['index']] = v['name']
      # Counts are supplied by the following bucket/hash records.
      entries << [v,actual.length]; actual << nil
    elsif line.start_with?('dwarf-apple-atom: ')
      actual << "A #{names.fetch(v['table'])} #{v['index']} #{v['type']} #{v['form']}\n"
    elsif line.start_with?('dwarf-apple-bucket: ')
      actual << "B #{names.fetch(v['table'])} #{v['index']} #{v['first']}\n"
    elsif line.start_with?('dwarf-apple-hash: ')
      actual << "X #{names.fetch(v['table'])} #{v['index']} #{v['hash']} #{v['offset']}\n"
    elsif line.start_with?('dwarf-apple-name: ')
      actual << "N #{names.fetch(v['table'])} #{v['hash']} #{v['index']} #{v['offset']} #{v['string-offset']} #{v['text-hex']} #{v['entries']}\n"
    elsif line.start_with?('dwarf-apple-entry: ') && v['die-known'] == 'true'
      actual << "E #{names.fetch(v['table'])} #{v['hash']} #{v['name']} #{v['index']} #{v['die-offset']} #{v['unit']} #{v['entry']}\n"
    elsif line.start_with?('dwarf-apple-value: ')
      actual << "V #{names.fetch(v['table'])} #{v['hash']} #{v['name']} #{v['entry']} #{v['index']} #{v['value']}\n"
    end
  end
  entries.each do |v,index|
    name = v['name']; buckets = actual.compact.count { |line| line.start_with?("B #{name} ") }; hashes = actual.compact.count { |line| line.start_with?("X #{name} ") }
    actual[index] = "H #{name} #{v['magic']} #{v['version']} #{v['hash-function']} #{buckets} #{hashes} #{v['header-length']} #{v['die-base']} #{v['entry-size']}\n"
  end
end
abort "Apple index mismatch:\n#{(expected-actual).first(8).join}#{(actual-expected).first(8).join}" unless actual.sort == expected.sort
