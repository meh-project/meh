data=File.binread(ARGV.fetch(0))
abort 'expected little-endian amd64 ELF executable' unless data.bytesize>=64 &&
 data.start_with?("\x7fELF\x02\x01".b) && [2,3].include?(data[16,2].unpack1('v')) && data[18,2].unpack1('v')==62
abort 'expected a FreeBSD ELF executable' if ARGV[1]=='freebsd/amd64' && data.getbyte(7)!=9
offset=data[32,8].unpack1('Q<');size=data[54,2].unpack1('v');count=data[56,2].unpack1('v')
abort 'invalid ELF program header table' unless offset>=64 && size>=56 && count>0 && offset+size*count<=data.bytesize
stacks=[]
count.times do |index|
 header=data[offset+index*size,size]
 stacks<<header[4,4].unpack1('V') if header[0,4].unpack1('V')==0x6474e551
end
abort 'expected one readable/writable non-executable GNU stack' unless stacks==[6]
