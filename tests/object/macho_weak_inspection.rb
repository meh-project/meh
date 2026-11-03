# Apple ld can encode -4 as an unsigned ten-byte value in a weak stream.
# Sign-extend that exact encoding in an inspection copy for LLVM's strict
# signed decoder. Runtime controls must continue to use the original image.
bytes = File.binread(ARGV.fetch(0))
at = 32
bytes.unpack1('@16V').times do
	cmd, size = bytes.byteslice(at, 8).unpack('V2')
	if cmd == 0x80000022
		offset, length = bytes.byteslice(at + 24, 8).unpack('V2')
		stream = bytes.byteslice(offset, length)
		unsigned = ([0x60, 0xfc] + [0xff] * 8 + [0x01]).pack('C*')
		signed = ([0x60, 0xfc] + [0xff] * 8 + [0x7f]).pack('C*')
		raise 'unexpected repeated Apple addend encoding' if stream.scan(unsigned).size > 1
		bytes[offset, length] = stream.gsub(unsigned, signed)
	end
	at += size
end
File.binwrite(ARGV.fetch(1), bytes)
