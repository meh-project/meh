root = ARGV.fetch(0)
rows = []
write = lambda do |name, bytes, expected = nil|
	File.binwrite(File.join(root, name), bytes)
	rows << [name, expected.nil? ? 'reject' : 'valid', expected || '-'].join("\t")
end
named = lambda do |kind, name, base = 24|
	length = (base + name.bytesize + 1 + 7) & ~7
	[kind, length, base].pack('V3') + "\0" * (base - 12) + name + "\0" * (length - base - name.bytesize)
end
thin = lambda do |commands, type = 2|
	body = commands.join
	[0xfeedfacf, 0x100000c, 0, type, commands.size, body.bytesize, 0, 0].pack('V8') + body
end
write.call('load-empty', thin.call([]), '[]')
commands = [named.call(0xc, '/private/lib A.dylib'), named.call(0x80000018, '@rpath/optional.dylib'), named.call(0x8000001c, '@executable_path/lib', 12)]
image = thin.call(commands)
expected = '[d=/private/lib A.dylib|w=@rpath/optional.dylib|r=@executable_path/lib|]'
write.call('load-ordered', image, expected)
write.call('load-dylib', thin.call(commands, 6), expected)
write.call('load-dyld', thin.call([named.call(0xe, '/usr/lib/dyld', 12)]), '[]')
write.call('load-custom-dyld', thin.call([named.call(0xe, '/private/dyld', 12)]))
write.call('load-relations', thin.call([0x8000001f, 0x80000023, 0x20].map { |kind| named.call(kind, '/private/lib.dylib') }), '[d=/private/lib.dylib|d=/private/lib.dylib|d=/private/lib.dylib|]')
[false, true].each do |wide|
	[false, true].each do |little|
		magic = wide ? 0xcafebabf : 0xcafebabe
		word = little ? 'V' : 'N'
		header = [magic, 1].pack(word + '2')
		entry = [0x100000c, 0].pack(word + '2')
		entry += wide ? [4096, image.bytesize].pack(little ? 'Q<2' : 'Q>2') : [4096, image.bytesize].pack(word + '2')
		entry += [12].pack(word)
		entry += [0].pack(word) if wide
		write.call("load-fat-#{wide ? 64 : 32}-#{little ? 'le' : 'be'}", header + entry + "\0" * (4096 - header.bytesize - entry.bytesize) + image, expected)
	end
end
write.call('load-short', image.byteslice(0, 31))
write.call('load-truncated', image.byteslice(0, image.bytesize - 1))
write.call('load-object', thin.call([], 1))
bad = image.dup; bad[4, 4] = [0x1000007].pack('V'); write.call('load-wrong-cpu', bad)
bad = image.dup; bad[16, 4] = [1].pack('V'); write.call('load-extra-commands', bad)
bad = image.dup; bad[20, 4] = [0xffffffff].pack('V'); write.call('load-large-table', bad)
bad = named.call(0xc, 'bad'); bad[8, 4] = [16].pack('V'); write.call('load-name-overlaps-header', thin.call([bad]))
bad = named.call(0xc, 'bad'); bad[8, 4] = [bad.bytesize].pack('V'); write.call('load-name-outside-command', thin.call([bad]))
bad = named.call(0xc, 'bad'); bad[24..-1] = 'X' * (bad.bytesize - 24); write.call('load-name-unterminated', thin.call([bad]))
write.call('load-empty-name', thin.call([named.call(0xc, '')]))
write.call('load-name-boundary', thin.call([named.call(0xc, '/' + 'x' * 4095)]), '[d=/' + 'x' * 4095 + '|]')
write.call('load-name-over-limit', thin.call([named.call(0xc, '/' + 'x' * 4096)]))
write.call('load-embedded-environment', thin.call([[0x27, 8].pack('V2')]))
write.call('load-prebound', thin.call([[0x10, 8].pack('V2')]))
write.call('load-unknown-required', thin.call([[0x8000007f, 8].pack('V2')]))
write.call('load-unknown-optional', thin.call([[0x7f, 8].pack('V2')]), '[]')
write.call('load-bad-alignment', thin.call([[0x7f, 12, 0].pack('V3')]))
write.call('load-rpath-limit', thin.call(Array.new(128) { named.call(0x8000001c, '/lib', 12) }), '[' + 'r=/lib|' * 128 + ']')
write.call('load-too-many-rpaths', thin.call(Array.new(129) { named.call(0x8000001c, '/lib', 12) }))
write.call('load-too-many-commands', thin.call(Array.new(65537) { [0x7f, 8].pack('V2') }))
File.write(File.join(root, 'metadata.tsv'), rows.join("\n") + "\n")
