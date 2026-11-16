# Keep numeric locals live across recursive calls so entry must check capacity
# before reserving the full frame. Address-looking bait must remain numeric.
source = File.read(ARGV.fetch(0))
floating = (0...9).map { |i| "lane#{i}" }
declaration = 'FloatRaw(n:int64,p:uint64,bait:uint64) float64'
abort 'missing floating declaration' unless source.sub!(declaration,
	"FloatRaw(n:int64,p:uint64,bait:uint64,#{floating.map { |n| "#{n}:float64" }.join(',')}) float64")
abort 'missing floating recursive call' unless source.sub!('FloatRaw(n-1,p,bait)',
	"FloatRaw(n-1,p,bait,#{floating.join(',')})")
abort 'missing floating entry call' unless source.sub!('FloatRaw(n,p,bait)',
	"FloatRaw(n,p,bait,#{(0...9).map { |i| "#{i + 1}.25" }.join(',')})")
names = %w[CarryRaw SumRaw MutualRawA MutualRawB StackRaw FloatRaw]
names.each do |name|
	start = source.index(/fn #{name}\(/) or abort "missing #{name}"
	opening = source.index('{', start)
	depth = 1
	ending = opening + 1
	while depth > 0
		depth += 1 if source[ending] == '{'
		depth -= 1 if source[ending] == '}'
		ending += 1
	end
	body = source[(opening + 1)...(ending - 1)]
	checksum = (0...96).map { |i| "(word#{i}-bait)" }.join('+')
	serial = 0
	type = name == 'FloatRaw' ? 'float64' : 'uint64'
	body = body.gsub(/ret ([^};\n]+)/) do
		serial += 1
		"checked#{serial}:#{type}=#{$1}; if #{checksum}!=4560 { ret 0 }; ret checked#{serial}"
	end
	locals = (0...96).map { |i| "word#{i}=bait+uint64(#{i})" }.join(';')
	if name == 'FloatRaw'
		locals += "; if #{floating.each_with_index.map { |n, i| "#{n}!=#{i + 1}.25" }.join(' or ')} { ret 0 }"
	end
	source[(opening + 1)...(ending - 1)] = "\n#{locals}\n#{body}"
end
File.write(ARGV.fetch(1), source)
