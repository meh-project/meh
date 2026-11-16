require 'fileutils'
source = File.read(ARGV.fetch(0))
output = ARGV.fetch(1)
FileUtils.mkdir_p(output)
locals = (0...96).map { |i| "word#{i}=bait+uint64(#{i})" }.join(';')
checksum = (0...96).map { |i| "(word#{i}-bait)" }.join('+')
cases = {
	'large' => ["fn LargeMixed(n:int64,bait:uint64) uint64 { #{locals}; if n<=0 { ret bait }; result=LargeMixed(n-1,bait); if #{checksum}!=4560 { ret 0 }; ret result }",
		'mixed frame exceeds bounded entry margin'],
	'address' => ['struct MixedCell { value:int64 }
@unsafe fn AddressMixed(n:int64) int64 { value=new MixedCell{value:7}; p=rawAddr(value); if n<=0 { ret int64(rawLoad64(p,0)) }; ret AddressMixed(n-1) }',
		'unsupported mixed address/callback expression'],
	'indirect' => ['@unsafe fn IndirectMixed(n:int64,p:uint64) uint64 { if n>0 { rawCallFn(p,p) }; ret p }',
		'unsupported mixed address/callback expression'],
	'borrow' => ['fn BorrowMixed(value:borrow[string],n:int64) uint64 { if n<=0 { ret uint64(len(value)) }; ret BorrowMixed(value,n-1) }',
		'unsupported mixed parameter']
}
cases.each do |name, (body, error)|
	File.write("#{output}/#{name}.meh", source + "\n" + body + "\n")
	File.write("#{output}/#{name}.error", error + "\n")
end
