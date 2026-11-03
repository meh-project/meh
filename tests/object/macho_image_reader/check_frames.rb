# Compare linked CIE/FDE structure and resolved PCs against LLVM's decoder,
# then compare CFI bytes independently against the original file contents.
image, reference, inspection = ARGV
expected = []
record = nil
File.foreach(reference) do |line|
  if (m = line.match(/^([0-9a-f]+)\s+([0-9a-f]+)\s+[0-9a-f]+\s+(CIE|FDE)(.*)$/))
    record = [m[3], m[1].to_i(16), m[2].to_i(16) + 4]
    expected << record
    if m[3] == 'FDE'
      fields = m[4].match(/cie=([0-9a-f]+) pc=([0-9a-f]+)\.\.\.([0-9a-f]+)/) or abort 'missing FDE fields'
      record.concat([fields[1].to_i(16), fields[2].to_i(16), fields[3].to_i(16) - fields[2].to_i(16)])
    end
  elsif record && record[0] == 'CIE'
    [/Version:\s+(\d+)/, /Code alignment factor:\s+(\d+)/,
     /Data alignment factor:\s+(-?\d+)/, /Return address column:\s+(\d+)/].each do |pattern|
      record << Regexp.last_match(1).to_i if pattern.match(line)
    end
  end
end
actual = []
cfi_count = 0
bytes = File.binread(image)
File.foreach(inspection) do |line|
  if (m = line.match(/^dwarf-cie: offset=(\d+) size=(\d+) version=(\d+) encoding=\d+ code-alignment=(\d+) data-alignment=(-?\d+) return-register=(\d+)$/))
    actual << ['CIE', *m.captures.map(&:to_i)]
  elsif (m = line.match(/^dwarf-fde: offset=(\d+) size=(\d+) cie=(\d+) start=(\d+) length=(\d+) encoding=\d+$/))
    actual << ['FDE', *m.captures.map(&:to_i)]
  elsif (m = line.match(/^  cfi: file-offset=(\d+) size=(\d+) hex=([0-9a-f]*)$/))
    raise 'CFI bytes differ' unless bytes.byteslice(m[1].to_i, m[2].to_i).unpack('H*')[0] == m[3]
    cfi_count += 1
  end
end
raise "frame mismatch: #{expected.inspect} vs #{actual.inspect}" unless expected == actual && expected.any? { |r| r[0] == 'FDE' }
raise 'missing CFI bytes' unless cfi_count == actual.length
