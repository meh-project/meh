# Compare decoded sites with LLVM's independent Mach-O tables. Current Apple
# ld emits a negative-addend form LLVM rejects; its other tables remain usable.
image, reference, inspection, mode = ARGV
raise 'unknown comparison mode' unless %w[all apple-current].include?(mode)
bytes = File.binread(image)
libraries = []; offset = 32
bytes.unpack1('@16V').times do
	kind, size = bytes.byteslice(offset, 8).unpack('V2')
	if [12, 0x80000018, 0x8000001f, 0x80000023, 32].include?(kind)
		start = bytes.unpack1("@#{offset + 8}V")
		libraries << bytes.byteslice(offset + start, size - start).split("\0", 2).first
	end
	offset += size
end
ordinals = {}
libraries.each_with_index { |path, index| ordinals[File.basename(path, '.dylib').split('.').first] = index + 1 }
expected = []; strong = []; stream = nil
File.readlines(reference).each do |line|
	stream = 'rebase' if line.start_with?('Rebase table:')
	stream = 'bind' if line.start_with?('Bind table:')
	stream = 'lazy-bind' if line.start_with?('Lazy bind table:')
	stream = 'weak-bind' if line.start_with?('Weak bind table:')
	fields = line.split
	if fields[0] == 'strong'
		strong << fields.fetch(1); next
	end
	next unless fields[0]&.start_with?('__')
	address = Integer(fields.fetch(2))
	if stream == 'rebase'
		raise 'unexpected fixture rebase type' unless fields[3] == 'pointer'
		expected << [stream, address, 1, 0, '', 0, 0]
	elsif stream == 'lazy-bind'
		expected << [stream, address, 1, ordinals.fetch(fields.fetch(3)), fields.fetch(4), 0, 0]
	else
		raise 'unexpected fixture binding type' unless fields[3] == 'pointer'
		ordinal = stream == 'weak-bind' ? -3 : ordinals.fetch(fields.fetch(5))
		symbol = fields.fetch(stream == 'weak-bind' ? 5 : 6)
		flags = line.include?('weak_import') ? 1 : 0
		expected << [stream, address, 1, ordinal, symbol, flags, Integer(fields.fetch(4))]
	end
end
actual = []; actual_strong = []; ordinary = []
File.readlines(inspection).each do |line|
	if line.start_with?('strong-definition: ')
		actual_strong << line.split.fetch(1); next
	end
	next unless line.start_with?('rebase: ', 'binding: ')
	fields = line.scan(/([\w-]+)=([^\s]*)/).to_h
	address = Integer(fields.fetch('address')); type = Integer(fields.fetch('type'))
	if line.start_with?('rebase: ')
		actual << ['rebase', address, type, 0, '', 0, 0]
	else
		ordinal = Integer(fields.fetch('ordinal'))
		raise 'incorrect dependency identity' if ordinal > 0 && fields['library'] != libraries.fetch(ordinal - 1)
		record = [fields.fetch('stream'), address, type, ordinal, fields.fetch('symbol'), Integer(fields.fetch('flags')), Integer(fields.fetch('addend'))]
		ordinary << record if record[0] == 'bind'
		actual << record unless mode == 'apple-current' && record[0] == 'bind'
	end
end
if mode == 'apple-current'
	getpid = ordinary.select { |record| record[4] == '_getpid' }
	raise 'missing Apple negative addend' unless getpid.any? { |record| record[6] == -4 }
	raise 'missing Apple backward address advance' unless getpid.each_cons(2).any? { |a, b| a[1] > b[1] }
end
raise "fixup mismatch: #{expected.sort.inspect} vs #{actual.sort.inspect}" unless actual.sort == expected.sort
raise "strong override mismatch: #{strong.inspect} vs #{actual_strong.inspect}" unless actual_strong.sort == strong.sort
raise 'fixture lost weak coalescing coverage' unless expected.any? { |record| record[0] == 'weak-bind' } && !strong.empty?
