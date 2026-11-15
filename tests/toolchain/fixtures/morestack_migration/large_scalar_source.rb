source, policy, output = ARGV
abort 'usage: large_scalar_source.rb SOURCE POLICY OUTPUT' unless output
text = File.read(source)
body = text[/^fn Recur\([^\n]+\n\{\n.*?^}/m] or abort 'missing recursive fixture'
locals = (0...96).map { |i| "\tw#{i}=n+#{i}\n" }.join
sum = (0...96).map { |i| "w#{i}" }.join('+')
abort 'missing entry' unless body.sub!("{\n", "{\n"+locals)
abort 'missing base return' unless body.sub!('ret a+b+c+d+e+f+g+int64(x+y+z)', 'ret a+b+c+d+e+f+g+int64(x+y+z)+'+sum)
abort 'missing recursive return' unless body.sub!('z+3)+n', 'z+3)+n+'+sum)
text = text.sub(/^fn Recur\([^\n]+\n\{\n.*?^}/m, body)
bit_body = text[/^fn BitRecur\([^\n]+\n\{[^\n]+\}/] or abort 'missing numeric bait fixture'
bit_header = bit_body.lines.first
bit_locals = (0...96).map { |i| "\tw#{i}=bait+uint64(#{i})\n" }.join
bit_sum = (0...96).map { |i| "(w#{i}-bait)" }.join('+')
bit_body_new = bit_header+"{\n"+bit_locals
bit_body_new += "\tif n<=0 { ret bait+#{bit_sum}-uint64(4560) }\n"
bit_body_new += "\tvalue=BitRecur(n-1,bait); ret value+#{bit_sum}-uint64(4560)\n}\n"
text.sub!(bit_body,bit_body_new)
# Also cover homes and incoming stack offsets beyond one liveness word, and
# all eight FP argument lanes saved by the bounded entry prefix.
integers = (0...96).map { |i| "a#{i}" }
floats = (0...8).map { |i| "x#{i}" }
params = integers.map { |name| name+':int64' }+floats.map { |name| name+':float64' }
args = integers.map { |name| name+'+1' }+floats.map { |name| name+'+0.5' }
text += "\nfn LargeParams(n:int64,#{params.join(',')}) float64\n{\n"
text += "\tif n<=0 { ret float64(#{integers.join('+')})+#{floats.join('+')} }\n"
text += "\tret LargeParams(n-1,#{args.join(',')})\n}\n"
File.write(output+'/main.meh', text)
control = File.read(policy)
# The base policy leaves 2 KB after each move. Larger frames need the
# requested reserve as well, within the policy's 8 KB allocation headroom.
abort 'missing migration headroom' unless control.sub!('limit = moved - 2048;', 'limit = moved - reserve - 2048;')
# The extra live locals sum to 96*n+4560 at each level, including zero.
abort 'missing numeric oracle' unless control.sub!('return 34 + 34*n + n*(n+1)/2;', 'return 34 + 34*n + n*(n+1)/2 + 96*n*(n+1)/2 + 4560*(n+1);')
signature = ['int64_t']+Array.new(96,'int64_t')+Array.new(8,'double')
declaration = "extern double LargeParams(#{signature.join(',')}) __asm__(PREFIX \"LargeParams\");\n"
abort 'missing C entry' unless control.sub!('int main(void) {',declaration+'int main(void) {')
values = (1..96).map(&:to_s)+(0...8).map { |i| "#{i}.5" }
check = "int64_t n = depths[i];\n\t\tif (LargeParams(n,#{values.join(',')}) != 4688.0+100.0*n) fail(\"large GP/FP/stack parameter ABI\");"
abort 'missing C depth controls' unless control.sub!('int64_t n = depths[i];',check)
File.write(output+'/driver.c', control)
