data = File.binread(ARGV.fetch(0))
at = 32
symbols = nil
data[16, 4].unpack1('L<').times do
	kind, size = data[at, 8].unpack('L<L<')
	if kind == 2
		offset, count = data[at + 8, 8].unpack('L<L<')
		symbols = count.times.map { |index| offset + index * 16 }
	end
	at += size
end
raise 'missing native table' unless symbols
object = symbols.find { |entry| data.getbyte(entry + 4) == 0x66 }
start = symbols.find { |entry| data.getbyte(entry + 4) == 0x24 && data[entry, 4].unpack1('L<') != 0 }
finish = symbols.find { |entry| data.getbyte(entry + 4) == 0x24 && data[entry, 4].unpack1('L<') == 0 }
raise 'missing debug-map fixture records' unless object && start && finish
{
	'size' => [finish + 8, [(1 << 64) - 1].pack('Q<')],
	'address' => [start + 8, [(1 << 64) - 1].pack('Q<')],
	'section' => [start + 5, "\0"],
	'orphan' => [start, [0].pack('L<')],
	'nested' => [finish, data[start, 4]],
	'missing' => [finish + 4, [0x80].pack('C')],
	'object' => [object, [0].pack('L<')]
}.each do |name, (offset, replacement)|
	bytes = data.dup
	bytes[offset, replacement.bytesize] = replacement
	File.binwrite(File.join(ARGV.fetch(1), "bad-debug-#{name}.image"), bytes)
end
