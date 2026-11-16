# Expand controlled fixtures with numeric homes that remain live after calls.
def large_frames(source, names, seed)
	names.each do |name|
		start = source.index(/fn #{name}\(/) or abort "missing #{name}"
		opening = source.index('{', start)
		depth = 1
		ending = opening + 1
		while depth > 0
			abort "unterminated #{name}" if ending >= source.length
			depth += 1 if source[ending] == '{'
			depth -= 1 if source[ending] == '}'
			ending += 1
		end
		checksum = (0...96).map { |i| "(word#{i}-#{seed})" }.join('+')
		body, extra = yield name, source[(opening + 1)...(ending - 1)], checksum
		locals = (0...96).map { |i| "word#{i}=#{seed}+uint64(#{i})" }.join(';')
		locals += extra if extra
		source[(opening + 1)...(ending - 1)] = "\n#{locals}\n#{body}"
	end
	source
end
