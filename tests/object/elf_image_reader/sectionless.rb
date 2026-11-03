require 'json'
require 'open3'
directory, dump = ARGV
Dir.glob([File.join(directory, '*.so'), File.join(directory, '*.pie')]).each do |path|
  bytes = File.binread(path); word = bytes.getbyte(4) * 4; big = bytes.getbyte(5) == 2
  formats = { 1 => 'C', 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }
  read = ->(at, width) { bytes.byteslice(at, width).unpack(formats.fetch(width))[0] }
  put = ->(data, at, value, width) { data[at, width] = [value].pack(formats.fetch(width)) }
  put.call(bytes, 24 + word * 2, 0, word)
  3.times { |i| put.call(bytes, 34 + word * 3 + i * 2, 0, 2) }
  name = File.basename(path)
  output = File.join(directory, "wire-sectionless-#{name}.elf")
  File.binwrite(output, bytes)
  # LLVM currently recovers sectionless symbols through SysV hashes only.
  # Its original section-backed symbol records provide an independent oracle
  # for GNU-only and MIPS-count recovery; symbol bytes remain unchanged.
  reference, status = Open3.capture2(dump, '--elf-output-style=JSON', '--file-header', '--sections', '--program-headers', '--symbols', '--dyn-symbols', '--relocations', '--expand-relocs', '--dynamic-table', path)
  raise 'LLVM symbol reference failed' unless status.success?
  symbols = JSON.parse(reference).fetch(0).fetch('DynamicSymbols')
  File.write(output + '.symbols.json', JSON.generate(symbols))
  File.write(output + '.source.json', reference)
  ph = read.call(24 + word, word); phsize = read.call(30 + word * 3, 2); count = read.call(32 + word * 3, 2)
  programs = count.times.map do |i|
    at = ph + i * phsize; start = at + (word == 4 ? 4 : 8)
    [read.call(at, 4), read.call(start, word), read.call(start + word, word), read.call(start + word * 3, word)]
  end
  dynamic = programs.find { |kind, _, _, _| kind == 2 }
  next unless dynamic
  tags = {}
  (dynamic[3] / (word * 2)).times do |i|
    at = dynamic[1] + i * word * 2; tag = read.call(at, word)
    break if tag == 0
    tags[tag] = [at, read.call(at + word, word)]
  end
  if read.call(18, 2) == 8 && tags.key?(4) && tags.key?(0x70000011)
    no_hash = bytes.dup; put.call(no_hash, tags.fetch(4)[0], 0x60000001, word)
    output = File.join(directory, "wire-sectionless-mips-count-#{name}.elf")
    File.binwrite(output, no_hash)
    File.write(output + '.symbols.json', JSON.generate(symbols))
    File.write(output + '.source.json', reference)
  end
  mapped = lambda do |address, size|
    load = programs.find { |kind, _, base, length| kind == 1 && address >= base && address - base + size <= length }
    raise 'fixture address is not mapped' unless load
    load[1] + address - load[2]
  end
  if word == 8 && !big && %w[undefined.so empty.so].include?(name)
    hash = mapped.call(tags.fetch(0x6ffffef5)[1], 16)
    no_buckets = bytes.dup; put.call(no_buckets, hash, 0, 4)
    put.call(no_buckets, hash + 4, 0, 4) if name == 'empty.so'
    output = File.join(directory, "wire-sectionless-no-buckets-#{name}.elf")
    File.binwrite(output, no_buckets); File.write(output + '.symbols.json', JSON.generate(symbols)); File.write(output + '.source.json', reference)
    if name == 'empty.so'
      null_prefix = bytes.dup; put.call(null_prefix, hash + 4, 0, 4)
      output = File.join(directory, 'wire-sectionless-null-prefix.elf')
      File.binwrite(output, null_prefix); File.write(output + '.symbols.json', JSON.generate(symbols)); File.write(output + '.source.json', reference)
    end
  end
  next unless word == 8 && !big && %w[x86_64-linux-gnu.so x86_64-linux-gnu-gnu.so].include?(name)
  save = lambda do |label, at, value, width|
    bad = bytes.dup; put.call(bad, at, value, width)
    File.binwrite(File.join(directory, "bad-sectionless-#{label}.elf"), bad)
  end
  if name == 'x86_64-linux-gnu-gnu.so'
    hash = mapped.call(tags.fetch(0x6ffffef5)[1], 16)
    buckets = read.call(hash, 4); first = read.call(hash + 4, 4); bloom = read.call(hash + 8, 4)
    array = hash + 16 + bloom * word
    raise 'fixture needs an unhashed undefined prefix' unless first > 1
    { gnu_buckets_extent: [hash, bytes.size + 1, 4], gnu_no_bloom: [hash + 8, 0, 4], gnu_bloom_shape: [hash + 8, 3, 4],
      gnu_first_limit: [hash + 4, 1000001, 4], gnu_bucket_prefix: [array, first - 1, 4],
      gnu_bucket_limit: [array, 1000001, 4], no_hash: [tags.fetch(0x6ffffef5)[0], 0x60000001, word],
      symbol_pointer: [tags.fetch(6)[0] + word, 0xffffffffffffffff, word], symbol_entry: [tags.fetch(11)[0] + word, 0, word],
      symbol_entry_extent: [tags.fetch(11)[0] + word, 0xffffffffffffffff, word],
      symbol_operand_conflict: [tags.fetch(11)[0], 6, word] }.each { |label, values| save.call(label, *values) }
    sym = mapped.call(tags.fetch(6)[1], 72)
    save.call('symbol_null', sym + 8, 1, word)
    save.call('symbol_name', sym + 24, tags.fetch(10)[1], 4)
    save.call('symbol_local_order', sym + 48 + 4, 2, 1)
    load = programs.find { |kind, _, base, length| kind == 1 && tags.fetch(0x6ffffef5)[1] >= base && tags.fetch(0x6ffffef5)[1] < base + length }
    scratch = load[1] + load[3] - 32; bad = bytes.dup
    [1, 1, 1, 0].each_with_index { |value, i| put.call(bad, scratch + i * 4, value, 4) }
    put.call(bad, scratch + 16, 0, 8); put.call(bad, scratch + 24, 1, 4); put.call(bad, scratch + 28, 2, 4)
    put.call(bad, tags.fetch(0x6ffffef5)[0] + word, load[2] + load[3] - 32, word)
    File.binwrite(File.join(directory, 'bad-sectionless-gnu_unterminated.elf'), bad)
  else
    hash = mapped.call(tags.fetch(4)[1], 8); buckets = read.call(hash, 4); symbols = read.call(hash + 4, 4)
    save.call('sysv_no_buckets', hash, 0, 4); save.call('sysv_no_symbols', hash + 4, 0, 4)
    save.call('sysv_symbol_limit', hash + 4, 1000001, 4); save.call('sysv_bucket_index', hash + 8, symbols, 4)
    save.call('sysv_chain_index', hash + 8 + buckets * 4, symbols, 4)
    gnu = mapped.call(tags.fetch(0x6ffffef5)[1], 16); bloom = read.call(gnu + 8, 4); count = read.call(gnu, 4)
    bad = bytes.dup; put.call(bad, gnu + 4, 1, 4)
    count.times { |i| put.call(bad, gnu + 16 + bloom * word + i * 4, 0, 4) }
    File.binwrite(File.join(directory, 'bad-sectionless-hash_disagreement.elf'), bad)
  end
end
