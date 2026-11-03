source, directory = ARGV
bytes = File.binread(source)
word = ->(at) { bytes.byteslice(at, 4).unpack('V')[0] }
at = 32; base = nil
word.call(16).times do
  base = word.call(at + 8) if word.call(at) == 0x1d
  at += word.call(at + 4)
end
raise 'missing signature fixture' unless base
child = base + bytes.byteslice(base + 16, 4).unpack('N')[0]
raise 'expected CodeDirectory first' unless bytes.byteslice(child, 4).unpack('N')[0] == 0xfade0c02
{ magic: [base, 1], length: [base + 4, bytes.size], count: [base + 8, 0xffffffff],
  child: [base + 16, bytes.size], identifier: [child + 20, bytes.size], hashes: [child + 28, 0xffffffff] }.each do |name, (offset, value)|
  bad = bytes.dup; bad[offset, 4] = [value].pack('N')
  File.binwrite(File.join(directory, "signature-bad-#{name}"), bad)
end
