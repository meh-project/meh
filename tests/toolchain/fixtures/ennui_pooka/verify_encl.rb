# Independently inspect ENCL framing and evaluate only the move-wide
# instructions expected for these constant-return fixtures. No runtime or ABI.
data = File.binread(ARGV.fetch(0))
expected = ARGV.fetch(1)
format = ARGV.fetch(2, 'encl')
raise 'ENCL magic' unless data[0, 4] == 'ENCL'
if format == 'encl3'
	raise 'ENCL outer length' unless data.bytesize >= 8 && data[4, 4].unpack('V') == [data.bytesize - 8]
	chunks = {}
	at = 8
	while at < data.bytesize
		raise 'truncated chunk' unless at + 8 <= data.bytesize
		id = data[at, 4]; length = data[at + 4, 4].unpack('V').first
		raise 'chunk extent/duplicate' unless at + 8 + length <= data.bytesize && !chunks.key?(id)
		raise 'HEAD order' if at == 8 && id != 'HEAD'
		chunks[id] = data[at + 8, length]
		at += 8 + length
		if length.odd?
			raise 'chunk padding' unless data.getbyte(at) == 0
			at += 1
		end
	end
	vocabulary = expected == 'mutable' ? ['HEAD', 'BUID', 'CODE', 'DATA', 'BSS '] : %w[HEAD BUID CODE]
	raise 'ENCL chunk vocabulary' unless chunks.keys == vocabulary
	raise 'HEAD fields' unless chunks.fetch('HEAD').unpack('V*') == [3, 2, 1, 0, 0]
	raise 'build identity' unless /\A[0-9a-f]{64}\z/.match(chunks.fetch('BUID'))
	code_bytes = chunks.fetch('CODE')
	if ENV['ENNUI_SDK'] && ARGV[3]
		require 'digest'
		require File.expand_path(ENV.fetch('ENNUI_SDK')) + '/tools/pooka'
		object_bytes = File.binread(ARGV[3])
		reference = Ennui.link([Ennui.decode(object_bytes)], 'mehfn.Entry', 2, Digest::SHA256.hexdigest(object_bytes))
		raise 'independent SDK linker mismatch' unless data == reference
	end
else
	raise 'ENCL header' unless data.bytesize >= 32
	version, header, reserved, entry, code, initialised, bss, dependencies, abi = data[4, 28].unpack('vvVVVVVvv')
	raise 'ENCL metadata' unless [version, header, reserved, entry, initialised, bss, dependencies, abi] == [1, 32, 0, 0, 0, 0, 0, 2]
	raise 'ENCL code extent' unless data.bytesize == 32 + code
	code_bytes = data[32, code]
end
raise 'ENCL code extent' unless code_bytes.bytesize > 0 && code_bytes.bytesize % 4 == 0
if expected == 'mutable'
	raise 'mutable initialiser' unless chunks.fetch('DATA').unpack('Q<*') == [42]
	raise 'mutable zero-fill' unless chunks.fetch('BSS ').unpack('V') == [8]
	data_base = (code_bytes.bytesize + 4095) & ~4095
	# Decode the actual ADRP and scaled load/store fields independently of the
	# linker. Check both DATA and BSS addresses at two page-aligned image bases.
	[0, 0x12345000].each do |base|
		pages = {}; accesses = []
		code_bytes.unpack('V*').each_with_index do |word, index|
			if (word & 0x9f000000) == 0x90000000
				imm = ((word >> 29) & 3) | (((word >> 5) & 0x7ffff) << 2)
				imm -= 1 << 21 if imm >= 1 << 20
				pages[word & 31] = ((base + index * 4) & ~4095) + imm * 4096
			elsif (word & 0xffc00000) == 0x91000000
				source = pages[(word >> 5) & 31]
				destination = word & 31
				if source
					pages[destination] = source + ((word >> 10) & 0xfff)
				else
					pages.delete(destination)
				end
			elsif [0xf9400000, 0xf9000000].include?(word & 0xffc00000)
				page = pages[(word >> 5) & 31]
				accesses << [(word >> 22) & 1, page + ((word >> 10) & 4095) * 8] if page
			end
		end
		raise 'image-relative DATA load' unless accesses.include?([1, base + data_base])
		raise 'image-relative BSS store' unless accesses.include?([0, base + data_base + 8])
	end
	puts "ENCL mutable DATA/BSS references: #{data.bytesize} bytes"
	exit
end
if expected == 'embedded'
	raise 'embedded constant missing from CODE' unless code_bytes.include?([1, 2, 3, 4, 5].pack('C*'))
	puts "ENCL embedded constant in CODE: #{data.bytesize} bytes"
	exit
end
expected = Integer(expected)
value = 0
words = code_bytes.unpack('V*')
# CPU schedulers can interleave constant moves with frame setup. Check the
# balanced frame and evaluate until the entry's RET, ignoring trailing helpers.
allocated = false; frame_pointer = false; restored = false; returned = false
stack_bytes = 0
words.each do |word|
	if (word & 0xffc003ff) == 0xd10003ff
		raise 'duplicate frame allocation' if allocated || restored
		stack_bytes = (word >> 10) & 0xfff
		raise 'invalid stack adjustment' if stack_bytes.zero? || stack_bytes % 16 != 0
		allocated = true
		next
	elsif (word & 0xffc003ff) == 0x910003ff
		unless allocated && !restored && stack_bytes > 0 && ((word >> 10) & 0xfff) == stack_bytes
			raise 'unbalanced stack adjustment'
		end
		restored = true
		next
	end
	case word
	when 0xa9bf7bfd
		raise 'duplicate frame allocation' if allocated || restored
		allocated = true; next
	when 0x910003fd
		raise 'frame pointer setup' unless allocated && !frame_pointer && !restored
		frame_pointer = true; next
	when 0xa8c17bfd
		raise 'frame restoration' unless allocated && frame_pointer && !restored
		restored = true; next
	when 0xd65f03c0
		raise 'unbalanced frame' if allocated && !restored
		returned = true; break
	end
	raise 'unexpected destination/instruction' unless (word & 31) == 0 && (word & 0x1f800000) == 0x12800000
	bits = (word >> 31) == 0 ? 32 : 64
	shift = ((word >> 21) & 3) * 16
	raise 'invalid shift' if shift >= bits
	immediate = ((word >> 5) & 0xffff) << shift
	mask = (1 << bits) - 1
	case (word >> 29) & 3
	when 0 then value = ~immediate & mask
	when 2 then value = immediate
	when 3 then value = (value & ~(0xffff << shift) | immediate) & mask
	else raise 'reserved move-wide encoding'
	end
end
raise 'missing entry return' unless returned
raise "wrong int64 return: #{value}" unless value == expected
puts "ENCL int64 return #{expected}: #{data.bytesize} bytes"
