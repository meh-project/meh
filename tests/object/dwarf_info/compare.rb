reference, inspection = ARGV
actual = []
# Go resolves DW_FORM_rnglistx to a section offset. The inspection preserves
# the encoded index and exposes the resolved offset through its list view.
views = {}; references = {}
File.foreach(inspection) do |line|
  v = line.scan(/([\w-]+)=([^\s]*)/).to_h
  views[v['index']] = v['offset'] if line.start_with?('dwarf-list-view: ')
  references[[v['unit'],v['die'],v['attribute']]] = v['view'] if line.start_with?('dwarf-list-reference: ')
end
File.foreach(inspection) do |line|
  if line.start_with?('dwarf-die: ')
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    actual << "D #{v['unit']} #{v['index']} #{v['offset']} #{v['tag']} #{v['parent']} #{v['children']}\n"
  elsif line.start_with?('dwarf-attribute: ')
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    kind = v['kind']
    value = v['value']
    case kind
    when 'string' then value = v['text-hex']
    when 'block' then value = v['block-hex']
    when 'signed' then kind = 'number'; value = v['signed']
    when 'flag' then value = (value.to_i != 0).to_s
    when 'reference'
    when 'range-index'
      kind = 'number'
      value = views.fetch(references.fetch([v['unit'],v['die'],v['name']]))
    else kind = 'number'
    end
    actual << "A #{v['unit']} #{v['die']} #{v['name']} #{kind} #{value}\n"
  end
end
expected = File.readlines(reference)
abort "DIE/attribute mismatch:\n#{(expected-actual).first(10).join}#{(actual-expected).first(10).join}" unless actual == expected && actual.any? { |r| r.start_with?('D ') }
