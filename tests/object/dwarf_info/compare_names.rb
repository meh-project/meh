reference, dies_reference, inspection, api = ARGV
tags = {'DW_TAG_array_type'=>1,'DW_TAG_class_type'=>2,'DW_TAG_enumeration_type'=>4,'DW_TAG_pointer_type'=>15,'DW_TAG_reference_type'=>16,'DW_TAG_compile_unit'=>17,'DW_TAG_structure_type'=>19,'DW_TAG_subroutine_type'=>21,'DW_TAG_typedef'=>22,'DW_TAG_union_type'=>23,'DW_TAG_inlined_subroutine'=>29,'DW_TAG_base_type'=>36,'DW_TAG_const_type'=>38,'DW_TAG_subprogram'=>46,'DW_TAG_variable'=>52,'DW_TAG_volatile_type'=>53,'DW_TAG_namespace'=>57,'DW_TAG_rvalue_reference_type'=>66}
forms = {'DW_FORM_data1'=>11,'DW_FORM_data2'=>5,'DW_FORM_data4'=>6,'DW_FORM_data8'=>7,'DW_FORM_udata'=>15,'DW_FORM_ref1'=>17,'DW_FORM_ref2'=>18,'DW_FORM_ref4'=>19,'DW_FORM_ref8'=>20,'DW_FORM_ref_udata'=>21,'DW_FORM_flag_present'=>25}
indexes = {'DW_IDX_compile_unit'=>1,'DW_IDX_type_unit'=>2,'DW_IDX_die_offset'=>3,'DW_IDX_parent'=>4,'DW_IDX_type_hash'=>5}
dies = {}
File.foreach(dies_reference) do |line|
  v = line.split
  dies[v[3].to_i] = [v[1],v[2],v[4]] if v[0] == 'D'
end
tables = []; table = nil; abbreviation = nil; name = nil; entry = nil; bucket = nil
File.foreach(reference) do |line|
  if (m = line.match(/^Name Index @ 0x([0-9a-f]+) \{/))
    table = {offset:m[1].to_i(16), fields:{}, units:[], buckets:{}, abbrevs:[], names:[]}; tables << table
    abbreviation = nil; name = nil; entry = nil; bucket = nil
  elsif table && (m = line.match(/^    (Length|Format|Version|CU count|Local TU count|Foreign TU count|Bucket count|Name count): (\S+)/))
    table[:fields][m[1]] = m[2] == 'DWARF32' ? 4 : m[2] == 'DWARF64' ? 8 : Integer(m[2])
  elsif table && (m = line.match(/^    Augmentation: '(.*)'/))
    table[:fields]['augmentation'] = m[1].unpack1('H*')
  elsif table && (m = line.match(/^    (CU|LocalTU|ForeignTU)\[(\d+)\]: (0x[0-9a-f]+)/))
    kind = {'CU'=>'compile','LocalTU'=>'local-type','ForeignTU'=>'foreign-type'}.fetch(m[1])
    table[:units] << [kind,m[2].to_i,Integer(m[3])]
  elsif table && (m = line.match(/^    Abbreviation (0x[0-9a-f]+) \{/))
    abbreviation = {code:Integer(m[1]),fields:[]}; table[:abbrevs] << abbreviation
  elsif table && (m = line.match(/^  Bucket (\d+) \[/))
    abbreviation = nil; name = nil; entry = nil; bucket = m[1].to_i; table[:buckets][bucket] = 0
  elsif table && (m = line.match(/^    Name (\d+) \{/))
    name = {index:m[1].to_i,hash:0,entries:[]}; table[:names] << name; entry = nil
    table[:buckets][bucket] = name[:index] if bucket && table[:buckets][bucket] == 0
  elsif name && (m = line.match(/^      Hash: (0x[0-9A-Fa-f]+)/))
    name[:hash] = Integer(m[1])
  elsif name && (m = line.match(/^      String: (0x[0-9a-f]+) "(.*)"/))
    name[:string] = Integer(m[1]); name[:text] = m[2].unpack1('H*')
  elsif name && (m = line.match(/^      Entry @ (0x[0-9a-f]+) \{/))
    entry = {offset:Integer(m[1]),values:{}}; name[:entries] << entry
  elsif entry && (m = line.match(/^        Abbrev: (0x[0-9a-f]+)/))
    entry[:abbrev] = Integer(m[1])
  elsif (entry || abbreviation) && (m = line.match(/^\s+Tag: (DW_TAG_\w+)/))
    (entry || abbreviation)[:tag] = tags.fetch(m[1])
  elsif entry && (m = line.match(/^        (DW_IDX_\w+): (.*)/))
    index = indexes.fetch(m[1]); value = m[2]
    entry[:values][index] = if index == 4
      value == '<parent not indexed>' ? -1 : Integer(value.match(/Entry @ (0x[0-9a-f]+)/)[1])
    else
      Integer(value)
    end
  elsif abbreviation && (m = line.match(/^      (DW_IDX_\w+): (DW_FORM_\w+)/))
    abbreviation[:fields] << [indexes.fetch(m[1]),forms.fetch(m[2])]
  end
end
expected = []
tables.each_with_index do |t,i|
  f = t[:fields]; width = f.fetch('Format'); finish = t[:offset] + f.fetch('Length') + (width == 8 ? 12 : 4)
  expected << "H #{i} #{t[:offset]} #{finish} #{f.fetch('Version')} #{width} #{['CU count','Local TU count','Foreign TU count','Bucket count','Name count'].map { |k| f.fetch(k) }.join(' ')} #{f.fetch('augmentation')}\n"
  t[:units].each { |u| expected << "U #{i} #{u.join(' ')}\n" }
  f['Bucket count'].times { |b| expected << "B #{i} #{b} #{t[:buckets].fetch(b)}\n" }
  t[:abbrevs].each do |a|
    expected << "A #{i} #{a.fetch(:code)} #{a.fetch(:tag)}\n"
    a[:fields].each_with_index { |v,j| expected << "F #{i} #{a[:code]} #{j} #{v.join(' ')}\n" }
  end
  abort 'reference name count differs' unless t[:names].length == f['Name count']
  t[:names].each do |n|
    name = n[:index]; expected << "N #{i} #{name} #{n[:hash]} #{n.fetch(:string)} #{n.fetch(:text)}\n"
    n[:entries].each_with_index do |e,j|
      expected << "E #{i} #{name} #{j} #{e[:offset]} #{e.fetch(:abbrev)} #{e.fetch(:tag)}\n"
      e[:values].each { |idx,v| expected << "#{idx == 4 ? 'P' : 'V'} #{i} #{name} #{j} #{idx == 4 ? v : "#{idx} #{v}"}\n" }
      cu = e[:values][1] || (f['CU count'] == 1 ? 0 : nil)
      if e[:values][3] && !e[:values][2]
        unit = t[:units].find { |kind,index,offset| kind == 'compile' && index == cu }
        abort 'reference DIE unit is ambiguous' unless unit
        offset = unit[2] + e[:values][3]; target = dies.fetch(offset)
        abort 'reference index and DIE tags differ' unless target[2].to_i == e[:tag]
        expected << "D #{i} #{name} #{j} #{offset} #{target[0]} #{target[1]}\n"
      end
    end
  end
end
if api
  actual = File.readlines(inspection)
else
  actual = []; tables = {}; entries = {}; values = Hash.new { |h,k| h[k] = [] }; refs = []
  File.foreach(inspection) do |line|
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    t = v['table']
    case line
    when /^dwarf-name-index: /
      tables[v['index']] = v
    when /^dwarf-name-unit: /
      actual << "U #{t} #{v['kind']} #{v['index']} #{v['value']}\n"
    when /^dwarf-name-bucket: /
      actual << "B #{t} #{v['index']} #{v['first']}\n"
    when /^dwarf-name-abbrev: /
      actual << "A #{t} #{v['code']} #{v['tag']}\n"
    when /^dwarf-name-encoding: /
      actual << "F #{t} #{v['abbreviation']} #{v['index']} #{v['attribute']} #{v['form']}\n"
    when /^dwarf-name-entry: /
      entries[[t,v['index']]] = v
    when /^dwarf-name-value: /
      values[[t,v['entry']]] << v
    when /^dwarf-name: /
      tables.fetch(t)['names'] = tables.fetch(t).fetch('names',0) + 1
      actual << "N #{t} #{v['index']} #{v['hash']} #{v['string-offset']} #{v['text-hex']}\n"
    when /^dwarf-name-reference: /
      refs << v
    end
  end
  tables.each do |i,t|
    counts = %w[compile local-type foreign-type].map { |kind| actual.count { |s| s.start_with?("U #{i} #{kind} ") } }
    buckets = actual.count { |s| s.start_with?("B #{i} ") }
    actual << "H #{i} #{t['offset']} #{t['end']} #{t['version']} #{t['offset-size']} #{counts.join(' ')} #{buckets} #{t.fetch('names',0)} #{t['augmentation-hex']}\n"
  end
  refs.each do |v|
    t = v['table']; name = v['name']; row = v['index']; key = [t,v['entry']]; e = entries.fetch(key)
    actual << "E #{t} #{name} #{row} #{e['offset']} #{e['abbreviation']} #{e['tag']}\n"
    actual << "D #{t} #{name} #{row} #{e['die-offset']} #{e['unit']} #{e['entry']}\n" if e['die-known'] == 'true'
    values[key].each do |value|
      if value['attribute'] == '4'
        parent = e['parent'] == '-1' ? -1 : entries.fetch([t,e['parent']])['offset']
        actual << "P #{t} #{name} #{row} #{parent}\n"
      else
        actual << "V #{t} #{name} #{row} #{value['attribute']} #{value['value']}\n"
      end
    end
  end
end
abort "DWARF name-index mismatch:\n#{(expected-actual).first(8).join}#{(actual-expected).first(8).join}" unless expected.sort == actual.sort
