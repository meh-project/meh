require 'yaml'

apple, native, mode = ARGV
maps = [apple, native].map { |path| YAML.load_file(path + '.map').fetch('objects') }
normalise = lambda do |objects|
	objects.map do |object|
		raise 'relative object path' unless object.fetch('filename').start_with?('/')
		raise 'loaded an unused archive member' if object.fetch('filename').include?('unselected.o')
		[object.fetch('filename'), object.fetch('timestamp'), object.fetch('type'),
		 object.fetch('symbols').map { |s| [s.fetch('sym'), s.fetch('objAddr'), s.fetch('size')] }.sort]
	end.sort
end
raise "debug map differs from Apple: #{mode}" unless normalise.call(maps[0]) == normalise.call(maps[1])

# Compare the CLI's semantic groups and joined ranges directly with dsymutil's
# independent decoder. Filenames and symbol names may contain spaces.
[apple, native].each_with_index do |path, which|
	objects = []
	File.foreach(path + '.inspect') do |line|
		if (match = line.match(/\Adebug-object: index=(\d+) record=\d+ end-record=\d+ timestamp=(\d+) subtype=\d+ descriptor=\d+ path=(.*)\n\z/))
			objects[match[1].to_i] = [match[3], match[2].to_i, []]
		elsif (match = line.match(/\Adebug-symbol: object=(\d+) record=\d+ end-record=-?\d+ type=\d+ section=\d+ address=(\d+) size=(\d+) resolved=(true|false) name=(.*)\n\z/))
			raise 'unresolved fixture symbol' unless match[4] == 'true'
			objects.fetch(match[1].to_i)[2] << [match[5], match[2].to_i, match[3].to_i]
		end
	end
	actual = objects.map { |name, timestamp, symbols| [name, timestamp, symbols.sort] }.sort
	expected = maps[which].map do |object|
		[object.fetch('filename'), object.fetch('timestamp'), object.fetch('symbols').map { |s| [s.fetch('sym'), s.fetch('binAddr'), s.fetch('size')] }.sort]
	end.sort
	raise "mob debug map differs from dsymutil: #{path}" unless actual == expected
end
symbols = maps[1].flat_map { |object| object.fetch('symbols') }
names = symbols.map { |s| s.fetch('sym') }
%w[_main _helper _hidden _visible].each { |name| raise "missing debug symbol #{name}" unless names.include?(name) }
%w[_unusedFunction _unusedGlobal].each do |name|
	raise "wrong dead-strip map for #{name}" unless names.include?(name) == !mode.start_with?('dead')
end

# The independent platform symbol printer gives final addresses. Compare every
# debug-map symbol still present as an ordinary nlist, including static data.
nlist = {}
File.foreach(native + '.nm') do |line|
	match = line.match(/\A([0-9a-fA-F]+) [a-zA-Z] (.+)\n\z/)
	nlist[match[2]] = match[1].to_i(16) if match
end
symbols.each do |symbol|
	name = symbol.fetch('sym')
	if nlist.key?(name)
		raise "wrong linked address for #{name}" unless nlist[name] == symbol.fetch('binAddr')
	elsif !mode.end_with?('-x')
		raise "debug symbol absent from native nlist: #{name}"
	end
end
File.open(native + '.lookups', 'w') do |file|
	{ '_main' => 'main.c', '_helper' => 'helper.c' }.each do |name, source|
		address = symbols.find { |symbol| symbol.fetch('sym') == name }.fetch('binAddr')
		file.puts("0x#{address.to_s(16)} #{source}")
	end
end
