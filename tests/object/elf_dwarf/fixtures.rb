require 'zlib'
directory = ARGV.fetch(0)
def integer(value, width, big)
  [value].pack({1=>'C', 2=>big ? 'n':'v', 4=>big ? 'N':'V', 8=>big ? 'Q>':'Q<'}.fetch(width))
end
def image(word, big, sections)
  names = "\0.shstrtab\0".b
  sections.each { |s| s[:name_offset] = names.bytesize; names << s.fetch(:name) << "\0" }
  entries = [{name_offset:0, type:0, data:''}, {name_offset:1, type:3, data:names}] + sections
  header = word == 8 ? 64 : 52; shsize = word == 8 ? 64 : 40
  bytes = "\0".b * header
  entries.drop(1).each do |s|
    s[:offset] = bytes.bytesize; bytes << s.fetch(:data)
  end
  sh = (bytes.bytesize + word - 1) / word * word
  bytes << "\0" * (sh - bytes.bytesize)
  entries.each do |s|
    values = [s.fetch(:name_offset), s.fetch(:type,1), s.fetch(:flags,0),0,s.fetch(:offset,0),s.fetch(:data).bytesize,s.fetch(:link,0),s.fetch(:info,0),s.fetch(:align,1),s.fetch(:entry,0)]
    widths = [4,4,word,word,word,word,4,4,word,word]
    bytes << values.zip(widths).map { |value,width| integer(value,width,big) }.join
  end
  bytes[0,16] = [127,69,76,70,word/4,big ? 2:1,1,0,0,0,0,0,0,0,0,0].pack('C*')
  machine = word == 8 ? (big ? 21:62) : (big ? 20:3)
  bytes[16,8] = integer(1,2,big)+integer(machine,2,big)+integer(1,4,big)
  bytes[24,word*3] = integer(0,word,big)*2 + integer(sh,word,big)
  tail = [0,header,0,0,shsize,entries.size,1]
  bytes[24+word*3,16] = integer(tail.shift,4,big)+tail.map { |v| integer(v,2,big) }.join
  bytes
end
def compressed(data, word, big, kind)
  return {data:data, flags:0} if kind == :raw
  payload = Zlib::Deflate.deflate(data)
  return {data:'ZLIB'+integer(data.bytesize,8,true)+payload,flags:0} if kind == :gnu
  header = integer(1,4,big)
  header << integer(0,4,big) if word == 8
  header << integer(data.bytesize,word,big) << integer(1,word,big)
  {data:header+payload,flags:0x800}
end
[4,8].each do |word|
  [false,true].each do |big|
    abbrev = [1,17,0,3,8,17,1,18,1,0,0,0].pack('C*')
    body = integer(4,2,big)+integer(0,4,big)+integer(word,1,big)+"\1wire-unit\0"+integer((1<<(word*8))-16,word,big)+integer((1<<(word*8))-8,word,big)
    info = integer(body.bytesize,4,big)+body
    [:raw,:zlib,:gnu].each do |kind|
      prefix = kind == :gnu ? '.zdebug_' : '.debug_'
      sections = [{name:prefix+'info'}.merge(compressed(info,word,big,kind)), {name:prefix+'abbrev'}.merge(compressed(abbrev,word,big,kind))]
      tag = "#{word*8}-#{big ? 'be':'le'}-#{kind}"
      File.binwrite(File.join(directory,"wire-#{tag}.elf"), image(word,big,Marshal.load(Marshal.dump(sections))))
      next unless word == 8 && !big
      bad = {}
      bad[:duplicate] = sections + [sections[0].dup]
      bad[:nobits] = sections.map(&:dup); bad[:nobits][0][:type] = 8
      if kind == :zlib
        {type:[0,3,4],reserved:[4,1,4],alignment:[16,3,8],huge:[8,268435457,8],size:[8,info.bytesize-1,8]}.each do |name,(offset,value,width)|
          copy = sections.map { |s| s.merge(data:s[:data].dup) }
          copy[0][:data][offset,width] = integer(value,width,false); bad[name] = copy
        end
        bad[:allocated] = sections.map(&:dup); bad[:allocated][0][:flags] |= 2
        bad[:truncated] = sections.map(&:dup); bad[:truncated][0][:data] = sections[0][:data][0,23]
        bad[:checksum] = sections.map { |s| s.merge(data:s[:data].dup) }; bad[:checksum][0][:data].setbyte(-1,sections[0][:data].getbyte(-1)^1)
      elsif kind == :gnu
        bad[:magic] = sections.map { |s| s.merge(data:s[:data].dup) }; bad[:magic][0][:data][0,4] = 'NOPE'
        bad[:huge] = sections.map { |s| s.merge(data:s[:data].dup) }; bad[:huge][0][:data][4,8] = integer(268435457,8,true)
        bad[:double] = sections.map(&:dup); bad[:double][0][:flags] = 0x800
      else
        bad[:truncated_unit] = sections.map(&:dup); bad[:truncated_unit][0][:data] = info[0,info.bytesize-1]
      end
      bad.each { |name,parts| File.binwrite(File.join(directory,"bad-#{kind}-#{name}.elf"),image(word,big,parts)) }
    end
  end
end
# Independent absolute REL/RELA records, including a negative implicit addend.
[4,8].each do |word|
  [false,true].each do |big|
    implicit = word == 4
    abbrev = [1,17,0,3,8,17,1,18,1,0,0,0].pack('C*')
    body = integer(4,2,big)+integer(0,4,big)+integer(word,1,big)+"\1wire-reloc\0"
    field = 4 + body.bytesize
    body << integer(implicit ? (1<<32)-2 : 0,word,big) << integer(10,word,big)
    info = integer(body.bytesize,4,big)+body
    symbol = if word == 8
      integer(0,4,big)+[3,0].pack('C*')+integer(4,2,big)+integer(3,8,big)+integer(0,8,big)
    else
      integer(0,4,big)+integer(3,4,big)+integer(0,4,big)+[3,0].pack('C*')+integer(4,2,big)
    end
    kind = word == 8 ? (big ? 38:1) : (big ? 2:1)
    rel = integer(field,word,big)+integer((1 << (word == 8 ? 32:8))|kind,word,big)
    rel << integer(2,word,big) unless implicit
    parts = [{name:'.debug_info',data:info}, {name:'.debug_abbrev',data:abbrev}, {name:'.text',data:"\0"*8}, {name:'.strtab',type:3,data:"\0"},
      {name:'.symtab',type:2,data:"\0"*symbol.bytesize+symbol,link:5,info:2,entry:symbol.bytesize},
      {name:implicit ? '.rel.debug_info':'.rela.debug_info',type:implicit ? 9:4,data:rel,link:6,info:2,entry:rel.bytesize}]
    write = lambda do |name,sections|
      data = image(word,big,sections)
      data[18,2] = integer(8,2,big) if word == 4 && big # MIPS32 uses REL; PPC32 uses RELA.
      File.binwrite(File.join(directory,name),data)
    end
    tag = "#{word*8}-#{big ? 'be':'le'}"
    write.call("wire-relocated-#{tag}.elf",Marshal.load(Marshal.dump(parts)))
    {unsupported:[word, (1 << (word == 8 ? 32:8)) | 255,word], offset:[0,info.bytesize-1,word], null_symbol:[word,kind,word], symbol_index:[word,(2 << (word == 8 ? 32:8))|kind,word]}.each do |name,(at,value,width)|
      copy = Marshal.load(Marshal.dump(parts)); copy[-1][:data][at,width] = integer(value,width,big)
      write.call("bad-reloc-#{tag}-#{name}.elf",copy)
    end
    copy = Marshal.load(Marshal.dump(parts)); copy[-1][:data] *= 2
    write.call("bad-reloc-#{tag}-overlap.elf",copy)
    copy = Marshal.load(Marshal.dump(parts)); at = symbol.bytesize + (word == 8 ? 6:14); copy[-2][:data][at,2] = integer(0,2,big)
    write.call("bad-reloc-#{tag}-undefined.elf",copy)
    next unless word == 8
    copy = Marshal.load(Marshal.dump(parts)); copy[-1][:data][8,8] = integer((1<<32)|(big ? 1:10),8,big)
    copy[-2][:data][symbol.bytesize+8,8] = integer(1<<32,8,big)
    copy[-2][:data][symbol.bytesize+6,2] = integer(0xfff1,2,big)
    write.call("bad-reloc-#{tag}-width.elf",copy)
  end
end
# Go does not apply R_X86_64_32S or negative explicit addends. Compare these
# signed/full-width boundaries with LLVM and independently specified values.
cases = {
  maximum32:[11,4,0x7fffffff,0,0x7fffffff], minimum32:[11,4,0xffffffff80000000,0,0x80000000],
  negative32:[11,4,0,-2,0xfffffffe], carry32:[11,4,0xffffffffffffffff,3,2],
  positive_overflow:[11,4,0x80000000,0,nil], negative_overflow:[11,4,0xffffffff7fffffff,0,nil],
  maximum64:[1,8,0xffffffffffffffff,0,0xffffffffffffffff], negative64:[1,8,0,-2,0xfffffffffffffffe],
  carry64:[1,8,0xffffffffffffffff,1,0], minimum_addend:[1,8,0x8000000000000005,-(1<<63),5]
}
cases.each do |name,(kind,width,value,addend,expected)|
  abbrev = [1,17,0,3,8,28,width == 4 ? 6:7,0,0,0].pack('C*')
  body = integer(4,2,false)+integer(0,4,false)+"\10\1relocation\0"
  at = body.bytesize + 4; body << integer(0,width,false)
  info = integer(body.bytesize,4,false)+body
  symbol = integer(0,4,false)+[0,0].pack('C*')+integer(0xfff1,2,false)+integer(value,8,false)+integer(0,8,false)
  rel = integer(at,8,false)+integer((1<<32)|kind,8,false)+integer(addend & ((1<<64)-1),8,false)
  parts = [{name:'.debug_info',data:info}, {name:'.debug_abbrev',data:abbrev}, {name:'.text',data:"\0"*8}, {name:'.strtab',type:3,data:"\0"},
    {name:'.symtab',type:2,data:"\0"*24+symbol,link:5,info:2,entry:24}, {name:'.rela.debug_info',type:4,data:rel,link:6,info:2,entry:24}]
  tag = expected ? "manual-reloc-#{name}" : "bad-reloc-#{name}"
  File.binwrite(File.join(directory,tag+'.elf'),image(8,false,parts))
  File.write(File.join(directory,tag+'.value'),expected.to_s) if expected
end
