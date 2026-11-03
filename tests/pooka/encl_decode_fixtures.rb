# Independent little-endian wire fixtures from Ennui's ENCL contracts.
dir = ARGV.fetch(0)
def chunk(kind, data)
  kind + [data.bytesize].pack('V') + data + (data.bytesize.odd? ? "\0" : '')
end
def executable(chunks)
  payload = chunks.join
  'ENCL' + [payload.bytesize].pack('V') + payload
end
def head(abi = 4, entry = 0)
  chunk('HEAD', [3, abi, 1, 0, entry].pack('V5'))
end
def fixup(destination, segment, offset)
  [destination, segment, 0, offset, 0].pack('VvvVV')
end
def legacy(version, abi, code, data = '', bss = 0, fixups = [])
  size = version == 1 ? 32 : 48
  bytes = 'ENCL' + [version, size, 0, 0, code.bytesize, data.bytesize, bss, 0, abi].pack('vvV5vv')
  return bytes + code if version == 1
  data_at = (size + code.bytesize + 15) & ~15
  fixups_at = (data_at + data.bytesize + 15) & ~15
  bytes += [fixups.length, 16, fixups_at, 0, 0].pack('vvV3')
  bytes += code
  bytes += "\0" * (data_at - bytes.bytesize) + data
  bytes += "\0" * (fixups_at - bytes.bytesize) + fixups.join
  bytes
end
ret = [0xd65f03c0].pack('V')
fixtures = {}
expected = []
add = lambda do |name, bytes, row|
  fixtures[name] = bytes
  expected << row
end
add.call('v1', legacy(1, 1, ret), '1 1 0 4 0 0 0 0')
add.call('v1-abi3', legacy(1, 3, ret * 1024), '1 3 0 4096 0 0 0 0')
v2 = legacy(2, 2, ret, "\0" * 8, 8, [fixup(0, 0, 0), fixup(8, 1, 15)])
add.call('v2', v2, '2 2 0 4 8 8 2 0')
add.call('v2-abi3', legacy(2, 3, ret, '', 4096), '2 3 0 4 0 4096 0 0')
simple = [head, chunk('BUID', "\0\xff".b), chunk('CODE', ret)]
v3 = executable(simple)
add.call('v3', v3, '3 4 0 4 0 0 0 3')
add.call('v3-abi1', executable([head(1), *simple.drop(1)]), '3 1 0 4 0 0 0 3')
many_fixups = Array.new(257) { |i| fixup(i * 8, i % 2, i % 2 == 0 ? 4099 : 4095) }
large = executable([head(4, 4096), chunk('CODE', ret * 1025), chunk('DATA', "\0" * 4096),
                    chunk('BSS ', [16].pack('V')), chunk('FIXU', many_fixups.join), chunk('BUID', 'odd')])
add.call('v3-large', large, '3 4 4096 4100 4096 16 257 6')
metadata = chunk('NOTE', "\xff\0a".b)
20.times { metadata = chunk('META', metadata) }
add.call('v3-metadata', executable([*simple, chunk('META', metadata)]), '3 4 0 4 0 0 0 25')
add.call('v3-bss', executable([*simple, chunk('BSS ', [16].pack('V')), chunk('FIXU', fixup(0, 1, 15))]), '3 4 0 4 0 16 1 5')
bad = {}
mutate = lambda do |name, bytes, at, value, format|
  changed = bytes.dup
  encoded = [value].pack(format)
  changed[at, encoded.bytesize] = encoded
  bad[name] = changed
end
mutate.call('v1-version', fixtures['v1'], 4, 4, 'v')
mutate.call('v1-header', fixtures['v1'], 6, 48, 'v')
mutate.call('v1-flags', fixtures['v1'], 8, 1, 'V')
mutate.call('v1-entry', fixtures['v1'], 12, 4, 'V')
mutate.call('v1-code-alignment', fixtures['v1'], 16, 3, 'V')
mutate.call('v1-code-limit', fixtures['v1-abi3'] + ret, 16, 4100, 'V')
mutate.call('v1-data', fixtures['v1'], 20, 1, 'V')
mutate.call('v1-dependencies', fixtures['v1'], 28, 1, 'v')
mutate.call('v1-abi0', fixtures['v1'], 30, 0, 'v')
mutate.call('v1-abi4', fixtures['v1'], 30, 4, 'v')
mutate.call('v2-abi1', v2, 30, 1, 'v')
mutate.call('v2-memory', v2, 24, 4096, 'V')
mutate.call('v2-count', v2, 32, 257, 'v')
mutate.call('v2-stride', v2, 34, 8, 'v')
mutate.call('v2-offset', v2, 36, 64, 'V')
mutate.call('v2-reserved', v2, 40, 1, 'C')
mutate.call('v2-code-padding', v2, 52, 1, 'C')
mutate.call('v2-data-padding', v2, 72, 1, 'C')
mutate.call('v2-duplicate', v2, 96, 0, 'V')
mutate.call('v2-destination-align', v2, 80, 1, 'V')
mutate.call('v2-destination-range', v2, 80, 16, 'V')
mutate.call('v2-segment', v2, 84, 2, 'v')
mutate.call('v2-fixup-reserved16', v2, 86, 1, 'v')
mutate.call('v2-target', v2, 88, 4, 'V')
mutate.call('v2-fixup-reserved32', v2, 92, 1, 'V')
mutate.call('v3-wrapper', v3, 4, 0, 'V')
mutate.call('v3-head-length', v3, 12, 16, 'V')
mutate.call('v3-revision', v3, 16, 2, 'V')
mutate.call('v3-abi', v3, 20, 5, 'V')
mutate.call('v3-architecture', v3, 24, 0, 'V')
mutate.call('v3-flags', v3, 28, 1, 'V')
mutate.call('v3-entry', v3, 32, 1, 'V')
bad['v3-duplicate'] = executable([*simple, simple[1]])
bad['v3-missing-code'] = executable(simple.take(2))
bad['v3-missing-buid'] = executable([simple[0], simple[2]])
bad['v3-empty-buid'] = executable([head, chunk('BUID', ''), simple[2]])
bad['v3-empty-code'] = executable([*simple.take(2), chunk('CODE', '')])
bad['v3-unknown'] = executable([*simple, chunk('XXXX', '')])
bad['v3-bss-size'] = executable([*simple, chunk('BSS ', '')])
bad['v3-fixu-size'] = executable([*simple, chunk('FIXU', "\0")])
bad['v3-duplicate-destination'] = executable([*simple, chunk('DATA', "\0" * 8), chunk('FIXU', fixup(0, 0, 0) * 2)])
bad['v3-fixup-target'] = executable([*simple, chunk('DATA', "\0" * 8), chunk('FIXU', fixup(0, 1, 8))])
bad['v3-padding'] = executable([head, chunk('BUID', 'x'), simple[2]])
bad['v3-padding'].setbyte(45, 1)
bad['v3-metadata'] = executable([*simple, chunk('META', 'x')])
bad['v3-nested-padding'] = executable([*simple, chunk('META', chunk('NOTE', 'x').tap { |s| s.setbyte(-1, 1) })])
bad['v3-head-marker-no-fallback'] = 'ENCL' + [1, 32].pack('v2') + 'HEAD' + "\0" * 24
fixtures.each { |name, bytes| File.binwrite(File.join(dir, name + '.encl'), bytes) }
bad.each { |name, bytes| File.binwrite(File.join(dir, 'bad-' + name + '.encl'), bytes) }
File.write(File.join(dir, 'valid.list'), fixtures.keys.join("\n") + "\n")
File.write(File.join(dir, 'expected'), expected.join("\n") + "\n")
