# Mutate an actual mld image so container checks pass but frame checks fail.
source, directory = ARGV
bytes = File.binread(source)
word = ->(at) { bytes.byteslice(at, 4).unpack('V')[0] }
sections = {}
at = 32
word.call(16).times do
  if word.call(at) == 0x19
    word.call(at + 64).times do |i|
      header = at + 72 + i * 80
      name = bytes.byteslice(header, 16).delete("\0")
      segment = bytes.byteslice(header + 16, 16).delete("\0")
      sections[[segment, name]] = [header, word.call(header + 48)]
    end
  end
  at += word.call(at + 4)
end
eh_header, eh = sections.fetch(['__TEXT', '__eh_frame'])
_, unwind = sections.fetch(['__TEXT', '__unwind_info'])
bad = bytes.dup
bad[eh, 4] = [0xfffffffe].pack('V')
File.binwrite(File.join(directory, 'frame-bad-length'), bad)
fde = eh + word.call(eh) + 4
raise 'expected first FDE after CIE' unless word.call(fde + 4) != 0
bad = bytes.dup
bad[fde + 16, 8] = [0xffffffffffffffff].pack('Q<')
File.binwrite(File.join(directory, 'frame-bad-range'), bad)
bad = bytes.dup
bad[eh_header, 16] = "__hidden_frame\0\0"
File.binwrite(File.join(directory, 'frame-bad-missing'), bad)
# Native mld emits regular second-level pages: replace a DWARF hint by a
# CIE offset, retaining the DWARF mode and all compact-table framing.
index = unwind + word.call(unwind + 20)
page = unwind + word.call(index + 4)
raise 'expected native regular unwind page' unless word.call(page) == 2
entries, count = bytes.byteslice(page + 4, 4).unpack('v2')
encoding = (0...count).map { |i| page + entries + i * 8 + 4 }.find do |offset|
  (word.call(offset) & 0x0f000000) == 0x03000000
end
raise 'missing native DWARF fixture' unless encoding
bad = bytes.dup
bad[encoding, 4] = [word.call(encoding) & 0xff000000].pack('V')
File.binwrite(File.join(directory, 'frame-bad-cie-hint'), bad)
bad = bytes.dup
bad[encoding, 4] = [word.call(encoding) + 1].pack('V')
File.binwrite(File.join(directory, 'frame-bad-interior-hint'), bad)
