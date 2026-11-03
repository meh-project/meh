range_reference, llvm_info, inspection, api = ARGV

def leb(value, signed = false)
  bytes = []
  loop do
    part = value & 127
    value >>= 7
    last = signed ? (value == 0 && part & 64 == 0 || value == -1 && part & 64 != 0) : value == 0
    bytes << (last ? part : part | 128)
    break if last
  end
  bytes
end

# Encode only the operations present in the independent LLVM fixture dump;
# reject new spellings instead of omitting an expression from the comparison.
def expression_bytes(text)
  text = text.strip
  text = text[0...-1] if text.count(')') == text.count('(') + 1
  operations = []; start = 0; depth = 0
  text.each_char.with_index do |character, index|
    depth += 1 if character == '('
    depth -= 1 if character == ')'
    if character == ',' && depth == 0
      operations << text[start...index].strip; start = index + 1
    end
  end
  abort 'unbalanced LLVM fixture expression' unless depth == 0
  operations << text[start..].strip
  operations.flat_map do |operation|
    case operation
    when /\ADW_OP_reg(\d+)(?:\s+.*)?\z/ then [0x50 + Regexp.last_match(1).to_i]
    when /\ADW_OP_breg(\d+)\s+.*?([+-]\d+)\z/ then [0x70 + Regexp.last_match(1).to_i, *leb(Regexp.last_match(2).to_i, true)]
    when /\ADW_OP_consts ([+-]?\d+)\z/ then [0x11, *leb(Regexp.last_match(1).to_i, true)]
    when /\ADW_OP_constu (0x[0-9a-f]+|\d+)\z/ then [0x10, *leb(Integer(Regexp.last_match(1))) ]
    when /\ADW_OP_lit(\d+)\z/ then [0x30 + Regexp.last_match(1).to_i]
    when /\ADW_OP_fbreg ([+-]?\d+)\z/ then [0x91, *leb(Regexp.last_match(1).to_i, true)]
    when /\ADW_OP_entry_value\s*\((.*)\)\z/
      inner = expression_bytes(Regexp.last_match(1)); [0xa3, *leb(inner.length), *inner]
    when 'DW_OP_stack_value' then [0x9f]
    when 'DW_OP_deref' then [0x06]
    else abort "unrecognised LLVM fixture expression: #{operation}"
    end
  end
end

expected = File.readlines(range_reference)
die = nil; attribute = nil
File.foreach(llvm_info) do |line|
  if (m = line.match(/^0x([0-9a-f]+):\s+DW_TAG_/))
    die = m[1].to_i(16); attribute = nil
  elsif line.include?('DW_AT_')
    attribute = nil
    if line.match?(/DW_AT_location\s+\[DW_FORM_(?:sec_offset|data4|data8)\]\s+\(0x[0-9a-f]+:/)
      attribute = 2
    end
  elsif attribute && (m = line.match(/^\s+\[0x([0-9a-f]+), 0x([0-9a-f]+)\): (.*)/))
    expected << "P #{die} #{attribute} #{m[1].to_i(16)} #{m[2].to_i(16)} #{expression_bytes(m[3]).pack('C*').unpack1('H*')}\n"
  end
end

if api
  actual = File.readlines(inspection)
else
  dies = {}; tables = {}; views = {}; rows = Hash.new { |h,k| h[k] = [] }; references = []
  File.foreach(inspection) do |line|
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    if line.start_with?('dwarf-die: ')
      dies[[v['unit'],v['index']]] = v['offset']
    elsif line.start_with?('dwarf-list-table: ')
      tables[v['index']] = v['location'] == 'true'
    elsif line.start_with?('dwarf-list-view: ')
      views[v['index']] = v['table']
    elsif line.start_with?('dwarf-list-reference: ')
      references << v
    elsif line.start_with?('dwarf-list-range: ') && %w[range default].include?(v['role'])
      rows[v['view']] << v
    end
  end
  actual = []
  references.each do |reference|
    die = dies.fetch([reference['unit'],reference['die']]); view = reference['view']
    location = tables.fetch(views.fetch(view))
    rows[view].each do |row|
      if row['role'] == 'default'
        actual << "D #{die} #{reference['attribute']} #{row['expression-hex']}\n"
      elsif location
        actual << "P #{die} #{reference['attribute']} #{row['start']} #{row['end']} #{row['expression-hex']}\n"
      else
        actual << "G #{die} #{reference['attribute']} #{row['start']} #{row['end']}\n"
      end
    end
  end
end
group = lambda { |lines| lines.group_by { |line| line.split[0,3] } }
abort "range/location mismatch:\n#{(expected-actual).first(8).join}#{(actual-expected).first(8).join}" unless group.call(expected) == group.call(actual)
