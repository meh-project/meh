require_relative 'large_frames'
source = File.read(ARGV.fetch(0))
integers = %w[a b c d e]
floating = (0...9).map { |i| "lane#{i}" }
declaration = 'mixedClass(value:OwnedNode,n:int64,p:uint64,code:uint64) OwnedNode'
parameters = ['value:OwnedNode', *integers.map { |n| "#{n}:int64" }, 'n:int64', 'p:uint64', 'code:uint64',
	*floating.map { |n| "#{n}:float64" }]
abort 'missing class declaration' unless source.sub!(declaration, "mixedClass(#{parameters.join(',')}) OwnedNode")
abort 'missing class recursion' unless source.sub!('mixedClass(value,n-1,p,code)',
	"mixedClass(value,#{integers.join(',')},n-1,p,code,#{floating.join(',')})")
abort 'missing class caller' unless source.sub!('mixedClass(value,n,p,code)',
	"mixedClass(value,1,2,3,4,5,n,p,code,#{(0...9).map { |i| "#{i + 1}.25" }.join(',')})")
names = %w[mixedOwned mixedClass mixedList mixedString mixedStringTake mixedTuple mixedNumeric numericTuple]
source = large_frames(source, names, 'uint64(n)') do |name, body, checksum|
	serial = 0
	body = body.gsub(/ret ([^};\n]+)/) do
		serial += 1
		if %w[mixedTuple numericTuple].include?(name)
			"largeWord#{serial},largeValue#{serial}=#{$1}; if #{checksum}!=4560 { ownedMismatch+=1 }; ret largeWord#{serial},largeValue#{serial}"
		else
			"largeResult#{serial}=#{$1}; if #{checksum}!=4560 { ownedMismatch+=1 }; ret largeResult#{serial}"
		end
	end
	extra = nil
	if name == 'mixedClass'
		checks = integers.each_with_index.map { |n, i| "#{n}!=#{i + 1}" }
		checks += floating.each_with_index.map { |n, i| "#{n}!=#{i + 1}.25" }
		extra = "; if #{checks.join(' or ')} { ownedMismatch+=1 }"
	end
	[body, extra]
end
File.write(ARGV.fetch(1), source)
