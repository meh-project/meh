require 'digest'
require 'fileutils'

root = ARGV.fetch(0)
rows = []
def put32(data, at, value, big = true)
	data[at, 4] = [value].pack(big ? 'N' : 'V')
end
def thin(hash_types = [2], subtype: 0, duplicate: false, limit: 4096)
	sizes = {2 => 32, 3 => 20, 4 => 48}
	directory_sizes = hash_types.map { |type| 93 + ((limit + 4095) / 4096) * sizes.fetch(type) }
	signature_size = 12 + hash_types.length * 8 + directory_sizes.sum
	image = "\0".b * limit
	image[0, 32] = [0xfeedfacf, 0x100000c, subtype, 2, duplicate ? 2 : 1, duplicate ? 32 : 16, 0, 0].pack('V8')
	image[32, 16] = [0x1d, 16, duplicate ? 0 : limit, signature_size].pack('V4')
	image[48, 16] = [0x1d, 16, limit, signature_size].pack('V4') if duplicate
	container = [0xfade0cc0, signature_size, hash_types.length].pack('N3')
	directories = []
	hashes = []
	offset = 12 + hash_types.length * 8
	hash_types.each_with_index do |type, index|
		length = directory_sizes[index]
		cd = "\0".b * 93
		cd[0, 36] = [0xfade0c02, length, 0x20400, 0x20002, 93, 88, 0, (limit + 4095) / 4096, limit].pack('N9')
		cd[36, 4] = [sizes.fetch(type), type, 0, 12].pack('C4')
		cd[88, 5] = "test\0".b
		algorithm = type == 4 ? Digest::SHA384 : Digest::SHA256
		image.bytes.each_slice(4096) { |page| cd << algorithm.digest(page.pack('C*'))[0, sizes.fetch(type)] }
		hashes << algorithm.hexdigest(cd)[0, 40]
		container << [index.zero? ? 0 : 0x1000 + index - 1, offset].pack('N2')
		directories << cd
		offset += cd.bytesize
	end
	[image + container + directories.join, hashes.join(',')]
end
def fat(images, wide: false, big: true)
	entry = wide ? 32 : 20
	output = "\0".b * 4096
	output[0, 8] = [wide ? 0xcafebabf : 0xcafebabe, images.length].pack(big ? 'N2' : 'V2')
	images.each_with_index do |image, index|
		start = (output.bytesize + 4095) / 4096 * 4096
		output << "\0".b * (start - output.bytesize)
		cpu, subtype = image[4, 8].unpack('V2')
		at = 8 + index * entry
		output[at, 8] = [cpu, subtype].pack(big ? 'N2' : 'V2')
		if wide
			output[at + 8, 24] = [start, image.bytesize].pack(big ? 'Q>2' : 'Q<2') + [12, 0].pack(big ? 'N2' : 'V2')
		else
			output[at + 8, 12] = [start, image.bytesize, 12].pack(big ? 'N3' : 'V3')
		end
		output << image
	end
	output
end
save = ->(name, data, expected = nil) do
	File.binwrite(File.join(root, name), data)
	rows << [name, expected ? 'exact' : 'reject', expected || '-']
end
baseline, baseline_hash = thin
save.call('sha256', baseline, baseline_hash)
[3, 4].each { |type| image, hashes = thin([type]); save.call("hash-type-#{type}", image, hashes) }
image, hashes = thin([2, 4]); save.call('alternate', image, hashes)
arm64e, arm64e_hash = thin(subtype: 2)
[false, true].product([false, true]).each do |wide, big|
	save.call("fat-#{wide}-#{big}", fat([baseline, arm64e], wide: wide, big: big), baseline_hash + ',' + arm64e_hash)
end
save.call('duplicate-zero-signature', thin(duplicate: true)[0])
code_directory = 4096 + 20
{
	'bad-version' => [8, 0x20700], 'scattered' => [44, 1],
	'bad-code-limit' => [32, 4095], 'bad-page-count' => [28, 2],
	'bad-hash-offset' => [16, 0xffffffff], 'bad-special-count' => [24, 0xffffffff],
	'bad-identifier-offset' => [20, 0], 'bad-directory-size' => [4, 0xffffffff]
}.each do |name, (offset, value)|
	image = baseline.dup; put32(image, code_directory + offset, value); save.call(name, image)
end
image = baseline.dup; image.setbyte(64, 1); save.call('changed-code-page', image)
image = baseline.dup; image.setbyte(code_directory + 92, 65); save.call('unterminated-identifier', image)
image = baseline.dup; image.setbyte(code_directory + 39, 63); save.call('oversized-page-shift', image)
image = baseline.dup; image.setbyte(code_directory + 37, 99); save.call('unknown-hash-type', image)
image = baseline.dup; put32(image, 4096 + 8, 0xffffffff); save.call('oversized-signature-index', image)
image = baseline.dup; put32(image, 4096 + 16, 0); save.call('signature-slot-in-index', image)
image = baseline.dup; put32(image, 32 + 4, 12); save.call('bad-load-command-size', image)
image = baseline.dup; put32(image, 20, 0xffffffff, false); save.call('oversized-load-commands', image)
image = fat([baseline, arm64e]); put32(image, 8 + 20 + 8, 4096); save.call('overlapping-fat-slices', image)
image = fat([baseline], wide: true); image[16, 8] = [0x8000000000000000].pack('Q>'); save.call('overflowing-fat-offset', image)
image = fat([baseline]); put32(image, 8, 0x1000007); save.call('fat-without-native-slice', image)
image = fat([baseline]); put32(image, 8 + 4, 2); save.call('fat-subtype-mismatch', image)
[0, 7, 31, 47, baseline.bytesize - 1].each { |size| save.call("truncated-#{size}", baseline[0, size]) }
save.call('script', "#!/bin/sh\nexit 0\n")
File.write(File.join(root, 'cases.tsv'), rows.map { |row| row.join("\t") }.join("\n") + "\n")
