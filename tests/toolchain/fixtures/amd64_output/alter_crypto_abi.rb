root, original, replacement, operation = ARGV
name = original[/extern fn (\w+)/, 1] or abort 'missing crypto symbol'
file = name == 'meh_aes_x86_available' ? 'aes_cpu_x86_64' : 'aes_hardware'
path = "#{root}/crypto/#{file}.meh"
source = File.read(path)
abort 'missing crypto declaration' unless source.sub!(original, replacement)
File.write(path, source)
files = case operation
when 'subbyte' then ['aes_core']
when 'available' then ['aes_cpu_x86_64']
when /^rounds:/ then ['aes_core', 'aes_gcm_core']
when /^product:/ then ['aes_ghash']
when 'none' then []
else abort 'unknown crypto ABI control'
end
files.each do |part|
  path = "#{root}/crypto/#{part}.meh"
  source = File.read(path)
  changed = case operation
  when 'subbyte'
    source.gsub!(/meh_aes_subbyte\(([^()]*)\)/, 'int64(meh_aes_subbyte(\1))')
  when 'available'
    source.sub!('ret meh_aes_x86_available()', 'ret int64(meh_aes_x86_available())')
  when /^rounds:(\w+)$/
    cast = $1
    source.gsub!(/meh_aes_encrypt\(([^,]+),([^,]+),/) { "meh_aes_encrypt(#{$1},#{cast}(#{$2.strip})," }
  when /^product:(\w+)$/
    cast = $1
    source.gsub!(/meh_aes_product\(([^,]+),/) { "meh_aes_product(#{cast}(#{$1})," }
  end
  abort 'missing crypto call operand' unless changed
  File.write(path, source)
end
