require 'digest'

image, platform, inspection = ARGV
bytes = File.binread(image)
blobs = {}; directories = []; hashes = {}
current = nil
File.foreach(inspection) do |line|
  if (m = line.match(/^signature-blob: index=(\d+) parent=(-?\d+) slot=(-?\d+) magic=(\d+) file-offset=(\d+) size=(\d+)$/))
    current = { index: m[1].to_i, parent: m[2].to_i, slot: m[3].to_i, magic: m[4].to_i, offset: m[5].to_i, size: m[6].to_i, fields: {} }
    blobs[current[:index]] = current
  elsif (m = line.match(/^code-directory: identifier=(.*) team=(.*)$/))
    current[:identifier] = m[1]; current[:team] = m[2]; directories << current
  elsif (m = line.match(/^  signature-field: ([a-z0-9-]+)=(\d+)$/))
    current[:fields][m[1]] = m[2].to_i
  elsif (m = line.match(/^signature-hash: blob=(\d+) slot=(-?\d+) hex=([a-f0-9]+)$/))
    key = [m[1].to_i, m[2].to_i]; raise 'duplicate hash' if hashes.key?(key)
    hashes[key] = m[3]
  elsif (m = line.match(/^signature-payload: blob=(\d+) file-offset=(\d+) size=(\d+) hex=([a-f0-9]*)$/))
    raise 'signature payload differs' unless bytes.byteslice(m[2].to_i, m[3].to_i).unpack('H*')[0] == m[4]
  end
end
raise 'expected one CodeDirectory' unless directories.size == 1
cd = directories.first; fields = cd[:fields]; reference = File.read(platform)
raise 'identifier differs from codesign' unless reference.lines.include?("Identifier=#{cd[:identifier]}\n")
team = cd[:team].empty? ? 'not set' : cd[:team]
raise 'team differs from codesign' unless reference.lines.include?("TeamIdentifier=#{team}\n")
metadata = reference.match(/^CodeDirectory v=([a-f0-9]+) size=(\d+) flags=0x([a-f0-9]+).* hashes=(\d+)\+(\d+) /) or abort 'missing codesign metadata'
expected = [metadata[1].to_i(16), metadata[2].to_i, metadata[3].to_i(16), metadata[4].to_i, metadata[5].to_i]
actual = [fields['version'], cd[:size], fields['flags'], fields['code-slots'], fields['special-slots']]
raise "CodeDirectory differs from codesign: #{expected.inspect} vs #{actual.inspect}" unless expected == actual
raise 'hash algorithm differs' unless reference.include?("Hash type=sha256 size=#{fields['hash-size']}\n") && fields['hash-type'] == 2
page_size = 1 << fields['page-shift']
raise 'page size differs' unless reference.include?("Page size=#{page_size}\n")
cdhash = Digest::SHA256.hexdigest(bytes.byteslice(cd[:offset], cd[:size]))[0, 40]
raise 'CodeDirectory hash differs from codesign' unless reference.lines.include?("CDHash=#{cdhash}\n")
# Independently hash file pages and indexed special blobs. Do not trust the
# reader's encoded hash table or a comparison with its own offsets alone.
code_limit = fields['code-limit']
raise 'page count differs' unless fields['code-slots'] == (code_limit + page_size - 1) / page_size
fields['code-slots'].times do |slot|
  count = [page_size, code_limit - slot * page_size].min
  expected_hash = Digest::SHA256.hexdigest(bytes.byteslice(slot * page_size, count))
  raise "code hash differs at #{slot}" unless hashes.fetch([cd[:index], slot]) == expected_hash
end
(1..fields['special-slots']).each do |slot|
  sibling = blobs.values.find { |blob| blob[:parent] == cd[:parent] && blob[:slot] == slot }
  expected_hash = sibling ? Digest::SHA256.hexdigest(bytes.byteslice(sibling[:offset], sibling[:size])) : '0' * 64
  raise "special hash differs at #{slot}" unless hashes.fetch([cd[:index], -slot]) == expected_hash
end
raise 'unexpected hash entries' unless hashes.size == fields['code-slots'] + fields['special-slots']
