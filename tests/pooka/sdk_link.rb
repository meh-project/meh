# Reuse objects/images produced by the public linker family. The independent
# Ennui SDK owns the executable contract; this check never writes into the SDK.
require 'json'
sdk = File.expand_path(ENV.fetch('ENNUI_SDK'))
require sdk + '/tools/pooka'
contract = JSON.parse(File.read(sdk + '/abi/definitions.json'))
raise 'SDK ENCL contract changed' unless contract.fetch('constants').values_at('ChunkedFormatVersion', 'Aarch64Identifier', 'PageBytes') == [3, 1, 4096]
root = File.expand_path(ARGV.fetch(0))
[4092, 4096, 4100].each do |size|
	stem = root + "/chunked-#{size}"
	object = Ennui.decode(File.binread(stem + '.pook'))
	expected = Ennui.link([object], 'Entry', 4, 'test-id')
	raise "SDK linker mismatch for CODE #{size}" unless expected == File.binread(stem + '.encl')
	puts "SDK ENCL differential CODE #{size}: complete image matches"
end
