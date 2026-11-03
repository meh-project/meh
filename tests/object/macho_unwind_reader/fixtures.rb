# Independent version-one compact-unwind wire fixtures from the platform ABI.
directory = ARGV.fetch(0)
def compressed(lsdas = [[0x1010, 0x9000]], common = 0x04000000)
	page = 60 + lsdas.length * 8
	header = [1, 28, 1, 32, 1, 36, 2].pack('V7')
	index = [0x1000, page, 60, 0x1030, 0, page].pack('V6')
	page_header = [3, 12, 3, 24, 2].pack('Vv4')
	rows = [0, (1 << 24) | 16, (2 << 24) | 32].pack('V3')
	header + [common, 0x8000].pack('V2') + index + lsdas.flatten.pack('V*') +
		page_header + rows + [0x52000000, 0x03000020].pack('V2')
end
fixtures = { 'compressed' => compressed }
fixtures['compressed-two-lsda'] = compressed([[0x1000, 0x9010], [0x1010, 0x9000]], 0x44000000)
fixtures['empty-index'] = [1, 28, 0, 28, 0, 28, 1, 0, 0, 40].pack('V10')
limited = compressed
limited[36, 4] = [0xffffffe0].pack('V')
limited[48, 4] = [0xfffffffc].pack('V')
limited[60, 4] = [0xfffffff0].pack('V')
limited[74, 2] = [2].pack('v')
fixtures['compressed-limit'] = limited
common_only = compressed
common_only[16, 4] = [0].pack('V')
common_only[56, 4] = [60].pack('V')
common_only[74, 2] = [1].pack('v')
common_only[76, 4] = [0, 0].pack('v2')
fixtures['compressed-common'] = common_only
bad = {}
mutate = lambda do |name, offset, value, format = 'V', source = fixtures['compressed']|
	bytes = source.dup; encoded = [value].pack(format); bytes[offset, encoded.bytesize] = encoded; bad[name] = bytes
end
bad['header-truncated'] = compressed[0, 27]
mutate.call('version', 0, 2)
mutate.call('common-offset', 4, 0xffffffff)
mutate.call('common-count', 8, 0xffffffff)
mutate.call('personalities', 16, 4)
mutate.call('index-offset', 20, 0xffffffff)
mutate.call('index-count', 24, 0xffffffff)
mutate.call('no-index', 24, 0)
mutate.call('sentinel-page', 52, 68)
mutate.call('sentinel-lsda', 36, 0xffffffff, 'V', fixtures['empty-index'])
mutate.call('bucket-order', 48, 0x1000)
mutate.call('lsda-backward', 56, 52)
mutate.call('lsda-stride', 56, 67)
mutate.call('page-kind', 68, 4)
mutate.call('entries-header', 72, 8, 'v')
mutate.call('empty-page', 74, 0, 'v')
mutate.call('page-count', 74, 1022, 'v')
mutate.call('encodings-overlap', 76, 16, 'v')
mutate.call('encodings-page-end', 76, 4096, 'v')
mutate.call('encodings-count', 78, 1024, 'v')
mutate.call('encoding-index', 80, 3 << 24)
mutate.call('first-delta', 80, 4)
mutate.call('entry-order', 84, 1 << 24)
mutate.call('function-end', 88, (2 << 24) | 0xffffff)
mutate.call('page-overlap-table', 12, 80)
mutate.call('lsda-outside', 60, 0x1030)
mutate.call('lsda-missing-flag', 92, 0x12000000)
mutate.call('lsda-missing-index', 56, 60)
mutate.call('lsda-no-function', 60, 0x1004)
mutate.call('personality-index', 92, 0x62000000)
mutate.call('lsda-duplicate', 68, 0x1000, 'V', fixtures['compressed-two-lsda'])
mutate.call('lsda-order', 68, 0x0ffc, 'V', fixtures['compressed-two-lsda'])
bad['page-truncated'] = compressed[0, 96]
reused = [1, 28, 1, 32, 1, 36, 3, 0x04000000, 0x8000].pack('V9')
reused += [0x1000, 88, 72, 0x1030, 88, 80, 0x1060, 0, 88, 0x1010, 0x9000, 0x1040, 0x9010].pack('V*')
reused += compressed.byteslice(68, 32)
bad['reused-page'] = reused
fixtures.each { |name, bytes| File.binwrite(File.join(directory, name + '.bin'), bytes) }
bad.each { |name, bytes| File.binwrite(File.join(directory, 'bad-' + name + '.bin'), bytes) }
File.write(File.join(directory, 'reader-fixtures'), fixtures.keys.join("\n") + "\n")
