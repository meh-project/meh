require 'fileutils'
source = File.read(ARGV.fetch(0))
output = ARGV.fetch(1)
FileUtils.mkdir_p(output)
parameters = (0...25).map { |i| "p#{i}:uint64" }.join(',')
values = (0...25).map { |i| "uint64(rawLoad64(p#{i},0))" }.join('+')
arguments = Array.new(25, 'p').join(',')
cases = {
	'large' => ["@unsafe fn WideMixed(#{parameters}) uint64 { ret #{values} }\n@unsafe fn WideMixedCaller() uint64 { p=runtime.CurrentFrame(); ret WideMixed(#{arguments}) }",
		'mixed entry roots exceed bounded entry margin'],
	'address' => ['struct MixedCell { value:int64 }
@unsafe fn AddressMixed(n:int64) int64 { value=new MixedCell{value:7}; p=rawAddr(value); if n<=0 { ret int64(rawLoad64(p,0)) }; ret AddressMixed(n-1) }',
		'unsupported mixed address/callback expression'],
	'indirect' => ['@unsafe fn IndirectMixed(n:int64,p:uint64) uint64 { if n>0 { rawCallFn(p,p) }; ret p }',
		'unsupported mixed address/callback expression'],
	'capture' => ['@unsafe fn CapturedFrame(n:int64) uint64 { p=runtime.CurrentFrame(); callback=fn() uint64 { ret p }; if n>0 { _=CapturedFrame(n-1) }; ret callback() }',
		'unsupported mixed address/callback expression'],
	'borrow' => ['struct BorrowCell { value:uint64 }
fn BorrowMixed(value:borrow[BorrowCell],n:int64) uint64 { if n<=0 { ret value.value }; ret BorrowMixed(value,n-1) }',
		'unsupported mixed parameter']
}
cases.each do |name, (body, error)|
	File.write("#{output}/#{name}.meh", source + "\n" + body + "\n")
	File.write("#{output}/#{name}.error", error + "\n")
end
