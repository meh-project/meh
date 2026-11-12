# Exercise frame/home boundaries and independently placed SysV stack arguments.
work = ARGV.fetch(0)
%w[scalar programme recursive no-globals].each { |name| Dir.mkdir(File.join(work,name)) }
source = "@mod frames\nmut Trace:uint64 = 0\nfn mark(value:uint64) uint64 { Trace += 1; ret value }\n"
ctype = {'uint64'=>'uint64_t', 'float64'=>'double'}
driver = "#include <stdint.h>\n#include <stdio.h>\n#ifndef FRAME_PREFIX\n#define FRAME_PREFIX \"frames.\"\n#endif\n"
checks = []
[31,63,64,65,96].each do |count|
 types = (0...count).map { |i| i.odd? ? 'float64' : 'uint64' }
 params = types.each_with_index.map { |t,i| "a#{i}:#{t}" }.join(',')
 terms = types.each_with_index.map { |t,i| "#{t=='float64' ? "a#{i}" : "float64(a#{i})"} * #{i+1}" }
 body = "ret #{terms.join(' + ')}"
 source << "fn Wide#{count}(#{params}) float64 { #{body} }\n"
 source << "fn wide#{count}(#{params}) float64 { #{body} }\n"
 values = types.each_with_index.map { |t,i| t=='float64' ? "float64(mark(seed+#{i+1}))+0.25" : "mark(seed+#{i+1})" }
 source << "extern fn Mirror#{count}(#{params}) float64\nfn CallC#{count}(seed:uint64) float64 { Trace=0; result=Mirror#{count}(#{values.join(',')}); if Trace != #{count} { ret -1.0 }; ret result + float64(seed) }\n"
 source << "fn Call#{count}(seed:uint64) float64 { Trace=0; result=wide#{count}(#{values.join(',')}); if Trace != #{count} { ret -1.0 }; ret result + float64(seed) }\n"
 driver << "extern double Wide#{count}(#{types.map { |t| ctype.fetch(t) }.join(',')}) __asm__(FRAME_PREFIX \"Wide#{count}\");\n"
 driver << "double Mirror#{count}(#{types.each_with_index.map { |t,i| "#{ctype.fetch(t)} a#{i}" }.join(',')}) {return #{types.each_with_index.map { |t,i| "a#{i}*#{i+1}" }.join('+')};}\nextern double CallC#{count}(uint64_t) __asm__(FRAME_PREFIX \"CallC#{count}\");\n"
 driver << "extern double Call#{count}(uint64_t) __asm__(FRAME_PREFIX \"Call#{count}\");\n"
 cvalues = types.each_with_index.map { |t,i| t=='float64' ? "((double)seed+#{i+1}.25)" : "(seed+#{i+1})" }
 expected = cvalues.each_with_index.map { |v,i| "#{v}*#{i+1}" }.join('+')
 checks << "{double expected=#{expected};if(Wide#{count}(#{cvalues.join(',')})!=expected || Call#{count}(seed)!=expected+(double)seed || CallC#{count}(seed)!=expected+(double)seed) {fprintf(stderr,\"frame arguments #{count} failed\\n\");return 1;}}"
end
# All locals remain live across a call and a loop; slots 1 and 65 differ.
source << "fn Locals(seed:uint64,flag:bool) uint64 {\n"
128.times { |i| source << "v#{i} = seed + #{i+1}\n" }
source << "_ = mark(seed); for i=0; i<3; i+=1 { if flag { v0 += 1; v64 += 2; v127 += 3 } else { v0 += 3; v64 += 1; v127 += 2 } }\nret #{(0...128).map { |i| "v#{i} * #{i+1}" }.join(' + ')} }\n"
driver << "extern uint64_t Locals(uint64_t,_Bool) __asm__(FRAME_PREFIX \"Locals\");\n"
checks << '{for(unsigned flag=0;flag<2;flag++) {uint64_t expected=0;for(unsigned i=0;i<128;i++) expected+=(seed+i+1)*(i+1);expected+=flag ? 3*(1+2*65+3*128) : 3*(3+65+2*128);if(Locals(seed,flag)!=expected) {fprintf(stderr,"large live locals failed\n");return 1;}}}'
# An acyclic chain beyond the old depth and aggregate stack limits.
24.times do |i|
 tail = i==23 ? 'seed' : "chain#{i+1}(seed)"
 source << "fn chain#{i}(seed:uint64) uint64 { value=seed+#{i+1}; value+=#{tail}; ret value }\n"
end
source << "fn Chain(seed:uint64) uint64 { ret chain0(seed) }\n"
driver << "extern uint64_t Chain(uint64_t) __asm__(FRAME_PREFIX \"Chain\");\n"
checks << 'if(Chain(seed)!=25*seed+300) {fprintf(stderr,"deep acyclic calls failed\n");return 1;}'
# Deep right operands keep more than 64 explicit temporaries alive.
expression='seed'
80.times { expression="seed + (#{expression})" }
source << "fn Expression(seed:uint64) uint64 { ret #{expression} }\n"
driver << "extern uint64_t Expression(uint64_t) __asm__(FRAME_PREFIX \"Expression\");\n"
checks << 'if(Expression(seed)!=81*seed) {fprintf(stderr,"deep expression failed\n");return 1;}'
File.write("#{work}/scalar/frames.meh",source)
File.write("#{work}/driver.c",driver+"int main(void) {for(uint64_t seed=0;seed<32;seed++) {#{checks.join("\n")}} puts(\"Process frame C controls pass\");return 0;}\n")
# Execute the same bodies from generated Linux startup, including owned locals.
source << "@asm linux/amd64 \"provider.S\"\nextern fn Frees() int64\nclass Box { value:uint64 }\nfn owned(seed:uint64) uint64 {\n"
96.times { |i| source << "p#{i}=new Box; p#{i}.value=seed+#{i+1}\n" }
source << "ret #{(0...96).map { |i| "p#{i}.value" }.join(' + ')} }\n"
source << "fn main() int64 { if Chain(7)!=475 or Expression(7)!=567 { ret 91 }; if Locals(7,true)!=#{(1..128).sum { |i| (7+i)*i }+3*(1+2*65+3*128)} { ret 92 }; if owned(7)!=5328 { ret 93 }; if owned(0)!=4656 { ret 94 }; if Frees()!=192 { ret 95 }; ret 0 }\n"
File.write("#{work}/programme/main.meh",source)
File.write("#{work}/recursive/main.meh","fn recurse(value:uint64) uint64 { if value==0 { ret 0 }; ret recurse(value-1) + 1 }\nfn main() int64 { ret int64(recurse(4)) }\n")
plain = "fn expression(seed:uint64) uint64 { ret #{expression} }\n"
[31,64].each do |count|
 plain << "fn frame#{count}(seed:uint64) uint64 {\n"
 count.times { |i| plain << "v#{i}=seed+#{i+1}\n" }
 plain << "ret #{(0...count).map { |i| "v#{i}" }.join(' + ')} }\n"
end
plain << "fn main() int64 { if expression(7)!=567 or frame31(7)!=713 or frame64(7)!=2528 { ret 96 }; ret 0 }\n"
File.write("#{work}/no-globals/main.meh",plain)
