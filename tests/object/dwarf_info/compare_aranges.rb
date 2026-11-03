reference, inspection, api = ARGV
expected = []; index = -1; offset = 0
File.foreach(reference) do |line|
  if (m = line.match(/^Address Range Header: length = 0x([0-9a-f]+), format = DWARF(32|64), version = 0x([0-9a-f]+), cu_offset = 0x([0-9a-f]+), addr_size = 0x([0-9a-f]+), seg_size = 0x([0-9a-f]+)/))
    length = m[1].to_i(16); width = m[2] == '64' ? 8 : 4
    abort 'unexpected segmented reference' unless m[6].to_i(16) == 0
    finish = offset + length + (width == 8 ? 12 : 4)
    expected << "H #{offset} #{finish} #{m[3].to_i(16)} #{width} #{m[5].to_i(16)} #{m[4].to_i(16)}\n"
    offset = finish; index += 1
  elsif (m = line.match(/^\[0x([0-9a-f]+), 0x([0-9a-f]+)\)/))
    address, finish = m.captures.map { |v| v.to_i(16) }
    expected << "R #{index} #{address} #{finish-address}\n"
  end
end
if api
  actual = File.readlines(inspection)
else
  actual = []
  File.foreach(inspection) do |line|
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    if line.start_with?('dwarf-aranges: ')
      actual << "H #{%w[offset end version offset-size address-size unit-offset].map { |k| v.fetch(k) }.join(' ')}\n"
    elsif line.start_with?('dwarf-arange: ')
      actual << "R #{%w[set address length].map { |k| v.fetch(k) }.join(' ')}\n"
      abort 'inconsistent printed range end' unless v['end'].to_i == v['address'].to_i + v['length'].to_i
    end
  end
end
abort "address-range mismatch:\n#{(expected-actual).first(8).join}#{(actual-expected).first(8).join}" unless actual == expected && expected.any? { |line| line.start_with?('R ') }
