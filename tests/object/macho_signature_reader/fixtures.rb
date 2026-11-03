# Independent wire fixtures from Apple's cs_blobs.h: integers are big-endian.
directory = ARGV.fetch(0)
def word(bytes, offset, value, width = 4)
  bytes[offset, width] = [value].pack({ 1 => 'C', 2 => 'n', 4 => 'N', 8 => 'Q>' }.fetch(width))
end
def code_directory(version, scatter = false)
  minimum = 44
  { 0x20100 => 48, 0x20200 => 52, 0x20300 => 64, 0x20400 => 88, 0x20500 => 96, 0x20600 => 108 }.each do |v, size|
    minimum = size if version >= v
  end
  bytes = "\0".b * minimum
  identifier = bytes.size; bytes << "fixture\0"
  team = 0
  if version >= 0x20200
    team = bytes.size; bytes << "TEAM\0"
  end
  scatter_offset = 0
  if scatter
    scatter_offset = bytes.size
    bytes << [1, 2, 0xffffffffffffffff, 0].pack('N2Q>2') << "\0" * 24
  end
  bytes << "s" * 64
  hash_offset = bytes.size; bytes << "c" * 64
  pre_encrypt = 0
  if version >= 0x20500
    pre_encrypt = bytes.size; bytes << "p" * 64
  end
  linkage = 0
  if version >= 0x20600
    linkage = bytes.size; bytes << "link"
  end
  word(bytes, 0, 0xfade0c02); word(bytes, 4, bytes.size)
  fields = [ ['version', 8, version], ['flags', 12, 0xffffffff], ['hash-offset', 16, hash_offset],
    ['identifier-offset', 20, identifier], ['special-slots', 24, 2], ['code-slots', 28, 2],
    ['code-limit', 32, 0xfffffff0], ['hash-size', 36, 32, 1], ['hash-type', 37, 2, 1],
    ['platform', 38, 0, 1], ['page-shift', 39, 14, 1] ]
  fields << ['scatter-offset', 44, scatter_offset] if version >= 0x20100
  if scatter
    fields.concat([['scatter-count', scatter_offset, 1], ['scatter-base', scatter_offset + 4, 2],
      ['scatter-target', scatter_offset + 8, 0xffffffffffffffff, 8], ['scatter-reserved', scatter_offset + 16, 0, 8]])
  end
  fields << ['team-offset', 48, team] if version >= 0x20200
  fields << ['code-limit64', 56, 0xffffffffffffffff, 8] if version >= 0x20300
  if version >= 0x20400
    fields.concat([['exec-base', 64, 0x8000000000000001, 8], ['exec-limit', 72, 0xffffffffffffffff, 8], ['exec-flags', 80, 1, 8]])
  end
  fields.concat([['runtime', 88, 0xffffffff], ['pre-encrypt-offset', 92, pre_encrypt]]) if version >= 0x20500
  if version >= 0x20600
    fields.concat([['linkage-hash-type', 96, 4, 1], ['linkage-application-type', 97, 2, 1],
      ['linkage-application-subtype', 98, 0xffff, 2], ['linkage-offset', 100, linkage], ['linkage-size', 104, 4]])
  end
  fields.each { |_, at, value, width| word(bytes, at, value, width || 4) }
  [bytes, fields.map { |name, _, value, _| "F #{name} #{value}\n" }.join, version >= 0x20200 ? 'TEAM' : '']
end
def blob_line(slot, parent, magic, offset, size, identifier = '', team = '')
  "B #{slot} #{parent} #{magic} #{offset} #{size} #{offset + 8} #{size - 8} #{identifier} #{team}\n"
end
def save(directory, name, bytes, expected = nil)
  File.binwrite(File.join(directory, name), bytes)
  File.write(File.join(directory, name + '.expected'), expected) if expected
end
[0x20000, 0x20100, 0x20200, 0x20300, 0x20400, 0x20500, 0x20600].each do |version|
  [false, true].each do |scatter|
    next if scatter && version < 0x20100
    bytes, fields, team = code_directory(version, scatter)
    expected = "H #{bytes.size} #{bytes.size} 1\n" + blob_line(-1, -1, 0xfade0c02, 0, bytes.size, 'fixture', team) + fields
    save(directory, "good-#{version.to_s(16)}-#{scatter}.bin", bytes, expected)
  end
end
cd, fields, team = code_directory(0x20400)
requirements = [0xfade0c01, 12, 0].pack('N3'); cms = [0xfade0b01, 8].pack('N2')
opaque = [0x12345678, 11].pack('N2') + "raw"
children = [[0, cd], [2, requirements], [0x10000, cms], [123, opaque]]
header_size = 12 + children.length * 8
used = header_size + children.sum { |_, b| b.size }
bytes = [0xfade0cc0, used, children.length].pack('N3'); offset = header_size
children.each { |slot, b| bytes << [slot, offset].pack('N2'); offset += b.size }
children.each { |_, b| bytes << b }; bytes << "\0" * 17
expected = "H #{bytes.size} #{used} 5\n" + blob_line(-1, -1, 0xfade0cc0, 0, used)
offset = header_size
children.each do |slot, b|
  magic = b.unpack('N')[0]
  expected << blob_line(slot, 0, magic, offset, b.size, slot == 0 ? 'fixture' : '', slot == 0 ? team : '')
  expected << fields if slot == 0
  offset += b.size
end
save(directory, 'good-superblob.bin', bytes, expected)
unordered = bytes.dup
unordered[12, 32] = bytes.byteslice(12, 32).scan(/.{8}/m).reverse.join
save(directory, 'good-unordered-index.bin', unordered, expected)
empty = [0xfade0cc0, 12, 0].pack('N3')
save(directory, 'good-empty.bin', empty, "H 12 12 1\n" + blob_line(-1, -1, 0xfade0cc0, 0, 12))
requirement = [0xfade0c00, 12, 1].pack('N3')
nested = [0xfade0c01, 32, 1, 3, 20].pack('N5') + requirement
nested = [0xfade0cc0, 52, 1, 2, 20].pack('N5') + nested
save(directory, 'good-nested.bin', nested, "H 52 52 3\n" + blob_line(-1, -1, 0xfade0cc0, 0, 52) +
  blob_line(2, 0, 0xfade0c01, 20, 32) + blob_line(3, 1, 0xfade0c00, 40, 12))
empty_cd, empty_fields, = code_directory(0x20000)
empty_cd = empty_cd.byteslice(0, 52)
[[4, 52], [16, 52], [24, 0], [28, 0], [32, 0]].each { |at, value| word(empty_cd, at, value) }
empty_fields = empty_fields.sub(/F hash-offset \d+/, 'F hash-offset 52').sub('F special-slots 2', 'F special-slots 0').
  sub('F code-slots 2', 'F code-slots 0').sub('F code-limit 4294967280', 'F code-limit 0')
save(directory, 'good-empty-hashes.bin', empty_cd, "H 52 52 1\n" + blob_line(-1, -1, 0xfade0c02, 0, 52, 'fixture') + empty_fields)
def mutate(directory, name, bytes)
  bad = bytes.dup; yield bad; save(directory, 'bad-' + name + '.bin', bad)
end
mutate(directory, 'magic', bytes) { |b| word(b, 0, 1) }
mutate(directory, 'length', bytes) { |b| word(b, 4, b.size + 1) }
mutate(directory, 'short', bytes) { |b| word(b, 4, 7) }
mutate(directory, 'count', bytes) { |b| word(b, 8, 0xffffffff) }
mutate(directory, 'duplicate-slot', bytes) { |b| word(b, 20, 0) }
mutate(directory, 'duplicate-offset', bytes) { |b| word(b, 24, header_size) }
mutate(directory, 'inside-index', bytes) { |b| word(b, 16, 12) }
mutate(directory, 'child-outside', bytes) { |b| word(b, 16, used) }
mutate(directory, 'child-length', bytes) { |b| word(b, header_size + 4, used) }
mutate(directory, 'child-short', bytes) { |b| word(b, header_size + 4, 7) }
mutate(directory, 'overlap', bytes) { |b| word(b, header_size + 4, cd.size + 1) }
mutate(directory, 'nested-count', bytes) { |b| word(b, header_size + cd.size + 8, 1) }
mutate(directory, 'directory-version', cd) { |b| word(b, 8, 0x10000) }
mutate(directory, 'directory-header', cd) { |b| word(b, 4, 43) }
mutate(directory, 'directory-reserved', cd) { |b| word(b, 40, 1) }
mutate(directory, 'directory-reserved3', cd) { |b| word(b, 52, 1) }
mutate(directory, 'hash-width', cd) { |b| word(b, 36, 0, 1) }
mutate(directory, 'special-count', cd) { |b| word(b, 24, 0xffffffff) }
mutate(directory, 'code-count', cd) { |b| word(b, 28, 0xffffffff) }
mutate(directory, 'hash-offset', cd) { |b| word(b, 16, b.size + 1) }
mutate(directory, 'identifier-header', cd) { |b| word(b, 20, 8) }
mutate(directory, 'identifier-outside', cd) { |b| word(b, 20, b.size) }
mutate(directory, 'identifier-unterminated', cd) { |b| word(b, 20, b.size - 1) }
mutate(directory, 'identifier-hashes', cd) { |b| word(b, 20, 101); b[101] = "\0" }
mutate(directory, 'team-outside', cd) { |b| word(b, 48, b.size) }
mutate(directory, 'scatter-outside', cd) { |b| word(b, 44, b.size) }
mutate(directory, 'scatter-unterminated', cd) { |b| word(b, 44, b.size - 24) }
modern, = code_directory(0x20600)
mutate(directory, 'preencrypt', modern) { |b| word(b, 92, b.size) }
mutate(directory, 'linkage', modern) { |b| word(b, 100, b.size) }
nested = [0xfade0c01, 12, 0].pack('N3')
18.times { nested = [0xfade0c01, 20 + nested.size, 1, 0, 20].pack('N5') + nested }
save(directory, 'bad-depth.bin', [0xfade0cc0, 20 + nested.size, 1, 0, 20].pack('N5') + nested)
