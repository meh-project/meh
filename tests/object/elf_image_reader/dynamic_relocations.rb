class DynamicRelocationFixture
  attr_reader :bytes, :word, :tags

  def initialize(path)
    @path = path; @bytes = File.binread(path); @word = @bytes.getbyte(4) * 4
    big = @bytes.getbyte(5) == 2
    @formats = { 1 => 'C', 2 => big ? 'n' : 'v', 4 => big ? 'N' : 'V', 8 => big ? 'Q>' : 'Q<' }
    ph = read(24 + @word, @word); width = read(30 + @word * 3, 2)
    @programs = read(32 + @word * 3, 2).times.map do |i|
      at = ph + i * width; start = at + (@word == 4 ? 4 : 8)
      [read(at, 4), read(start, @word), read(start + @word, @word), read(start + @word * 3, @word)]
    end
    dynamic = @programs.find { |p| p[0] == 2 }; @tags = {}
    (dynamic[3] / (@word * 2)).times do |i|
      at = dynamic[1] + i * @word * 2; tag = read(at, @word); break if tag == 0
      @tags[tag] = [at, read(at + @word, @word)]
    end
  end

  def read(at, width)
    @bytes.byteslice(at, width).unpack(@formats.fetch(width))[0]
  end

  def put(data, at, value, width = @word)
    data[at, width] = [value].pack(@formats.fetch(width))
  end

  def value(tag)
    @tags.fetch(tag)[1]
  end

  def set(data, tag, value)
    put(data, @tags.fetch(tag)[0] + @word, value)
  end

  def remove(data, tag)
    put(data, @tags.fetch(tag)[0], 0x60000010)
  end

  def mapped(address, size)
    load = @programs.find { |kind, _, base, length| kind == 1 && address >= base && address - base + size <= length }
    raise 'fixture range is not mapped' unless load
    load[1] + address - load[2]
  end

  def save(name, data, good = true)
    path = File.join(File.dirname(@path), "#{good ? 'wire' : 'bad'}-dynamic-reloc-#{name}.elf")
    File.binwrite(path, data)
    return unless good
    %w[source.json symbols.json].each { |suffix| File.write(path + '.' + suffix, File.read(@path + '.' + suffix)) }
  end
end

directory = ARGV.fetch(0)
%w[x86_64-linux-gnu aarch64-linux-gnu i386-linux-gnu].each do |target|
  %w[relative relative-plain].each do |flavour|
    fixture = DynamicRelocationFixture.new(File.join(directory, "wire-sectionless-#{target}-#{flavour}.so.elf"))
    bytes = fixture.bytes.dup; fixture.remove(bytes, 6)
    fixture.save("no-symbols-#{target}-#{flavour}", bytes)
  end
end

fixture = DynamicRelocationFixture.new(File.join(directory, 'wire-sectionless-x86_64-linux-gnu.so.elf'))
raise 'expected adjacent RELA and PLT fixture tables' unless fixture.value(7) + fixture.value(8) == fixture.value(23)
bytes = fixture.bytes.dup; fixture.set(bytes, 8, fixture.value(8) + fixture.value(2))
fixture.save('contained-plt', bytes)
native = File.binread(File.join(directory, 'x86_64-linux-gnu.so'))
fixture.set(native, 8, fixture.value(8) + fixture.value(2)); fixture.save('contained-plt-native', native)
bytes = fixture.bytes.dup; fixture.set(bytes, 7, fixture.value(23)); fixture.set(bytes, 8, fixture.value(2))
fixture.save('exact-alias', bytes)
bytes = fixture.bytes.dup
[8, 2].each { |tag| fixture.set(bytes, tag, 0) }
[7, 23].each { |tag| fixture.set(bytes, tag, 0xffffffffffffffff) }
fixture.set(bytes, 9, 0); fixture.save('empty-unused', bytes)

{ main_pointer: 7, main_size: 8, main_entry: 9, plt_pointer: 23, plt_size: 2, plt_form: 20, symbols: 6 }.each do |name, tag|
  bytes = fixture.bytes.dup; fixture.remove(bytes, tag); fixture.save("missing-#{name}", bytes, false)
end
{ main_pointer: [7, 0xffffffffffffffff], main_size: [8, 0xffffffffffffffff], main_entry: [9, 1],
  huge_entry: [9, 0xffffffffffffffff], partial_entry: [8, 1], plt_form: [20, 9],
  plt_partial: [2, 1], plt_unaligned_overlap: [23, fixture.value(7) + 1] }.each do |name, (tag, value)|
  bytes = fixture.bytes.dup; fixture.set(bytes, tag, value); fixture.save("invalid-#{name}", bytes, false)
end
bytes = fixture.bytes.dup; fixture.put(bytes, fixture.tags.fetch(20)[0], 7)
fixture.save('conflicting-pointer', bytes, false)
bytes = fixture.bytes.dup; fixture.put(bytes, fixture.mapped(fixture.value(7), 24) + 8, (1000001 << 32) | 6)
fixture.save('symbol-index', bytes, false)

fixture = DynamicRelocationFixture.new(File.join(directory, 'wire-sectionless-x86_64-linux-gnu-relative.so.elf'))
{ pointer: 36, size: 35, entry: 37 }.each do |name, tag|
  bytes = fixture.bytes.dup; fixture.remove(bytes, tag); fixture.save("relr-missing-#{name}", bytes, false)
end
{ pointer: [36, 0xffffffffffffffff], partial: [35, fixture.value(35) - 1], entry: [37, 16] }.each do |name, (tag, value)|
  bytes = fixture.bytes.dup; fixture.set(bytes, tag, value); fixture.save("relr-#{name}", bytes, false)
end
bytes = fixture.bytes.dup; fixture.put(bytes, fixture.mapped(fixture.value(36), 8), 3)
fixture.save('relr-first-bitmap', bytes, false)
native = File.binread(File.join(directory, 'x86_64-linux-gnu-relative.so'))
fixture.set(native, 36, fixture.value(36) + 8); fixture.set(native, 35, fixture.value(35) - 8)
fixture.save('relr-view-bitmap', native, false)
