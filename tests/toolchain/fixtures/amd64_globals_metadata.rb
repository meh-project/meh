# Independent ELF reader: verify storage layout, local symbols and RELA fields.
image=File.binread(ARGV.fetch(0)); object=File.binread(ARGV.fetch(1))
raise 'not ELF64' unless [image,object].all?{|s|s[0,7]=="\x7fELF\x02\x01\x01"}
phoff=image[32,8].unpack1('Q<'); count=image[56,2].unpack1('v'); loads=[]; stack=false
count.times do |n|
 type,flags,off,va,_,files,mem,align=image[phoff+56*n,56].unpack('V2Q<6')
 if type==1
  raise 'bad load' unless files<=mem && off+files<=image.bytesize && align==4096 && off%align==va%align
  loads << [flags,off,va,files,mem]
 elsif type==0x6474e551
  stack=flags==6
 else
  raise 'unexpected segment'
 end
end
raise 'unsafe segments' unless stack && loads.map(&:first)==[5,6] && loads[0][2]+loads[0][4]<=loads[1][2] && loads[1][4]>loads[1][3]
shoff=object[40,8].unpack1('Q<'); number,names=object[60,4].unpack('v2')
sections=number.times.map{|n|object[shoff+64*n,64].unpack('V2Q<4V2Q<2')}
strings=sections[names]; strings=object[strings[4],strings[5]]
name=->(n){strings[n..].split("\0",2).first}
byname=sections.to_h{|s|[name.call(s[0]),s]}
data=byname.fetch('.data'); bss=byname.fetch('.bss')
raise 'storage metadata' unless data[1]==1 && bss[1]==8 && data[2]==3 && bss[2]==3 && data[8]==8 && bss[8]==8 && data[5]==56 && bss[5]==9
symtab=byname.fetch('.symtab'); strtab=sections[symtab[6]]; strtab=object[strtab[4],strtab[5]]
symbols=(symtab[5]/24).times.map do |n|
 at=symtab[4]+n*24; name,info,_,section,value,size=object[at,24].unpack('VCCvQ<2')
 [strtab[name..].split("\0",2).first,info,section,value,size]
end
globals=symbols.select{|s|s[0].start_with?('var.globals.')}
raise 'global symbol count' unless globals.size==9
expected={'Initial'=>(1<<64)-73,'zero'=>0,'maximum'=>(1<<64)-1,'minimum'=>1<<63,
 'enabled'=>1,'Disabled'=>0,'trailing'=>17,'real'=>[1.0].pack('E').unpack1('Q<'),
 'single'=>[16777219.0].pack('E').unpack1('Q<')}
globals.each do |s|
 raise 'global binding/type/alignment' unless s[1]==1 && [1,8].include?(s[4]) && s[3]%s[4]==0
 section=sections[s[2]]; raise 'symbol extent' unless s[3]+s[4]<=section[5]
 value=section[1]==8 ? 0 : object[section[4]+s[3],s[4]].unpack1(s[4]==1 ? 'C' : 'Q<')
 raise "folded global bits: #{s[0]}" unless value==expected.fetch(s[0].delete_prefix('var.globals.'))
end
relocations=0
sections.select{|s|s[1]==4}.each do |s|
 target=sections[s[7]]
 (s[5]/24).times do |n|
  off,info,addend=object[s[4]+24*n,24].unpack('Q<2q<'); symbol=symbols.fetch(info>>32)
  next unless symbol[0].start_with?('var.')
  raise 'global relocation' unless info&0xffffffff==2 && addend==-4 && off+4<=target[5] && object[target[4]+off,4]=="\0"*4
  relocations+=1
 end
end
raise 'missing global relocations' unless relocations>10
puts 'Global ELF storage, local symbols, PC32 addends and RX/RW/stack metadata pass'
