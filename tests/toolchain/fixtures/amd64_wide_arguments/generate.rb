# Generate signatures and C callers from one parameter table. The C compiler
# supplies the independent SysV argument placement and mathematical controls.
work = ARGV.fetch(0)
specs = {
 'GP9'=>['uint64']*9, 'GP11'=>['uint64']*11,
 'FP9'=>['float64']*9, 'FP10'=>['float64']*10,
 'Mixed18'=>['float64','uint64']*9,
 'Mixed10'=>['float64']*4+['uint64']+['float64']*5
}
ctype = {'uint64'=>'uint64_t','float64'=>'double'}
source = "@mod arguments\nmut Trace:uint64 = 0\nfn argumentOnce(value:uint64,marker:uint64) uint64 { Trace = Trace * 10 + marker; ret value }\n"
discards = ->(count,used) { (0...count).reject { |i| used.include?(i) }.map { |i| "_ = a#{i}; " }.join }
driver = <<~C
 #include <stdint.h>
 #include <stdio.h>
 #ifndef ARGUMENT_PREFIX
 #define ARGUMENT_PREFIX "arguments."
 #endif
C
checks = []
specs.each do |name, types|
 floating = types.include?('float64')
 result = floating ? 'float64' : 'uint64'
 params = types.each_with_index.map { |t,i| "a#{i}:#{t}" }.join(',')
 terms = types.each_with_index.map { |t,i| "#{floating && t!='float64' ? "float64(a#{i})" : "a#{i}"} * #{i+1}" }
 source << "fn #{name}(#{params}) #{result} { ret #{terms.join(' + ')} }\n"
 if %w[GP9 FP9 Mixed10].include?(name)
  source << "fn #{name.downcase}(#{params}) #{result} { ret #{terms.join(' + ')} }\n"
 end
 driver << "extern #{ctype.fetch(result)} #{name}(#{types.map { |t| ctype.fetch(t) }.join(',')}) __asm__(ARGUMENT_PREFIX \"#{name}\");\n"
 values = types.each_with_index.map { |t,i| t=='float64' ? "((double)seed+#{i+1}.25)" : "(seed+#{i+1})" }
 expected = values.each_with_index.map { |v,i| "#{v}*#{i+1}" }.join('+')
 checks << "if(#{name}(#{values.join(',')}) != #{expected}) { fprintf(stderr,\"#{name} argument placement failed\\n\");return 1; }"
end
%w[GP9 FP9].each do |name|
 values = (1..9).map { |i| "argumentOnce(base+#{i},uint64(#{i}))" }
 values.map! { |v| "float64(#{v}) + 0.25" } if name=='FP9'
 source << "fn Call#{name}(base:uint64,keep:float64) float64 { Trace=0; value=#{name.downcase}(#{values.join(',')}); if Trace != 123456789 { ret -1.0 }; ret keep + float64(value) }\n"
 driver << "extern double Call#{name}(uint64_t,double) __asm__(ARGUMENT_PREFIX \"Call#{name}\");\n"
 offset = name=='FP9' ? '0.25' : '0.0'
 checks << "{ double expected=2.5;for(unsigned i=1;i<=9;i++) expected+=((double)seed+i+#{offset})*i;if(Call#{name}(seed,2.5)!=expected) { fprintf(stderr,\"Call#{name} staging/order/live value failed\\n\");return 1; } }"
end
params11 = (0...11).map { |i| "a#{i}:uint64" }.join(',')
source << "fn gp11guard(#{params11}) uint64 { " + (0...11).map { |i| "if a#{i} != #{i+1} { ret 0 }; " }.join + "ret a0 + a10 }\n"
source << "fn CallGP11() uint64 { ret gp11guard(#{(1..11).map { |i| "uint64(#{i})" }.join(',')}) }\n"
mixed_values = specs.fetch('Mixed10').each_with_index.map { |t,i| t=='float64' ? "#{i+1}.25" : "uint64(#{i+1})" }
source << "fn CallMixed10() float64 { ret mixed10(#{mixed_values.join(',')}) }\n"
driver << "extern uint64_t CallGP11(void) __asm__(ARGUMENT_PREFIX \"CallGP11\");\nextern double CallMixed10(void) __asm__(ARGUMENT_PREFIX \"CallMixed10\");\n"
mixed_expected = specs.fetch('Mixed10').each_with_index.sum { |t,i| (i+1+(t=='float64' ? 0.25 : 0))*(i+1) }
checks << "if(CallGP11()!=12 || CallMixed10()!=#{mixed_expected}) { fprintf(stderr,\"wide private call failed\\n\");return 1; }"
narrow_params = (0...6).map { |i| "a#{i}:uint64" } + ['a6:int8','a7:uint16','a8:int32','a9:bool','a10:uint64']
source << "fn NarrowStack(#{narrow_params.join(',')}) int64 { ret int64(a0+a1+a2+a3+a4+a5) + int64(a6)*3 + int64(a7)*5 + int64(a8)*7 + int64(a9)*11 + int64(a10) }\n"
# Match bridgeScalarC: Meh exports carry integer parameters in canonical
# 64-bit slots, while bool keeps the public C boolean representation.
driver << "extern int64_t NarrowStack(#{(['uint64_t']*6+['int64_t','uint64_t','int64_t','_Bool','uint64_t']).join(',')}) __asm__(ARGUMENT_PREFIX \"NarrowStack\");\n"
checks << <<~'C'
 { int8_t small=(int8_t)(seed*3);uint16_t wide=(uint16_t)(65535-seed);int32_t negative=-100000-(int32_t)seed;_Bool flag=(seed&1)!=0;uint64_t last=UINT64_C(0x123456789)+seed;
   int64_t expected=(int64_t)(seed*6+15)+(int64_t)small*3+(int64_t)wide*5+(int64_t)negative*7+(int64_t)flag*11+(int64_t)last;
   if(NarrowStack(seed,seed+1,seed+2,seed+3,seed+4,seed+5,small,wide,negative,flag,last)!=expected) { fprintf(stderr,"narrow signed/unsigned/boolean stack arguments failed\n");return 1; } }
C
[29,30].each do |count|
 params = (0...count).map { |i| "a#{i}:uint64" }.join(',')
 body = count==30 ? 'a29' : 'a0+a28'
 used = count==30 ? [29] : [0,28]
 source << "fn Edge#{count}(#{params}) uint64 { #{discards.call(count,used)}ret #{body} }\n"
 driver << "extern uint64_t Edge#{count}(#{(['uint64_t']*count).join(',')}) __asm__(ARGUMENT_PREFIX \"Edge#{count}\");\n"
 values = (0...count).map { |i| "seed+#{i}" }.join(',')
 expected = count==30 ? 'seed+29' : 'seed*2+28'
 checks << "if(Edge#{count}(#{values}) != #{expected}) { fprintf(stderr,\"parameter frame edge failed\\n\");return 1; }"
end
driver << "int main(void) { for(uint64_t seed=0;seed<128;seed++) { #{checks.join("\n")} } puts(\"Wide scalar C ABI controls pass\");return 0; }\n"
File.write("#{work}/main.meh",source)
File.write("#{work}/driver.c",driver)
params31 = (0...31).map { |i| "a#{i}:uint64" }.join(',')
File.write("#{work}/parameters.meh","@mod rejection\nfn Parameters(#{params31}) uint64 { #{discards.call(31,[30])}ret a30 }\n")
params30 = (0...30).map { |i| "a#{i}:uint64" }.join(',')
File.write("#{work}/record-result.meh","@mod rejection\nstruct Pair { value:uint64 }\nfn RecordResult(#{params30}) Pair { #{discards.call(30,[29])}ret new Pair{value:a29} }\n")
params12 = (0...12).map { |i| "a#{i}:uint64" }.join(',')
File.write("#{work}/call-stack.meh","@mod rejection\nfn tooDeep(#{params12}) uint64 { #{discards.call(12,[0,11])}ret a0+a11 }\nfn CallStack() uint64 { ret tooDeep(#{(1..12).map { |i| "uint64(#{i})" }.join(',')}) }\n")
