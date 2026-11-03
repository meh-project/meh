# Independent opcode vectors using the constants in Apple's mach-o/loader.h.
directory = ARGV.fetch(0)
def uleb(value)
	output = ''.b
	loop do
		part = value & 127; value >>= 7
		output << (value.zero? ? part : part | 128)
		break if value.zero?
	end
	output
end
def sleb(value)
	output = ''.b
	loop do
		part = value & 127; value >>= 7
		done = (value.zero? && (part & 64).zero?) || (value == -1 && (part & 64) != 0)
		output << (done ? part : part | 128)
		break if done
	end
	output
end
def b(*values) values.pack('C*') end
cases = []; expected = []
add = lambda do |name, stream, bytes, records, sizes = [256, 256], dylibs = 32, limit = 32|
	File.binwrite(File.join(directory, name), bytes)
	cases << [name, stream, sizes.join(','), dylibs, limit, records ? 'ok' : 'bad'].join('|')
	if records
		expected << "#{name} OK"
		records.each { |record| expected << "#{name} #{record}" }
	end
end
rebase = b(0x11, 0x20, 0, 0x52, 0x30, 8, 0x41, 0x60, 2, 0x70, 8, 0x80, 2, 8, 0x50,
	0x21, 3, 0x51, 0x12, 0x51, 0x13, 0x51, 0, 0, 0)
add.call('all-rebases', 'rebase', rebase,
	[0, 8, 32, 40, 48, 64, 80].map { |offset| "R 0 #{offset} 1" } + ['R 1 3 1', 'R 1 11 2', 'R 1 19 3'])
add.call('rebase-extent', 'rebase', b(0x11, 0x20, 0, 0x51), ['R 0 0 1'])
add.call('rebase-truncated-repeat', 'rebase', b(0x11, 0x20, 0, 0x80, 1), nil)
add.call('segment15', 'rebase', b(0x11, 0x2f, 0, 0x51, 0), ['R 15 0 1'], [64] * 16)
maximum = (1 << 64) - 1
add.call('unsigned-rebase', 'rebase', b(0x11, 0x20) + uleb(maximum - 8) + b(0x51, 0), ["R 0 #{maximum - 8} 1"], [maximum])
add.call('zero-repeat', 'rebase', b(0x60, 0, 0x80, 0) + uleb(maximum) + b(0), [], [0], 0, 0)
prefix = b(0x11, 0x40) + "_symbol\0" + b(0x51, 0x70, 0)
bind = prefix + b(0x90, 0x80, 8, 0xa0, 8, 0xb1, 0xc0, 2, 8, 0x20, 16, 0x41) + "_é\0".b +
	b(0x60) + sleb(-4) + b(0x71, 0, 0x90, 0x3f, 0x90, 0x30, 0x90, 0x3e, 0x90, 0x3d, 0x90, 0x52, 0x90, 0x53, 0x90, 0, 0)
records = [0, 16, 32, 48, 64].map { |offset| "B bind 0 #{offset} 1 1 _symbol 0 0" }
[16, -1, 0, -2, -3].each_with_index { |ordinal, i| records << "B bind 1 #{i * 8} 1 #{ordinal} _é 1 -4" }
records += ['B bind 1 40 2 -3 _é 1 -4', 'B bind 1 48 3 -3 _é 1 -4']
add.call('all-bindings', 'bind', bind, records)
add.call('signed-addends', 'bind', prefix + b(0x60) + sleb(-(1 << 63)) + b(0x90, 0x60) + sleb((1 << 63) - 1) + b(0x90, 0),
	["B bind 0 0 1 1 _symbol 0 #{-(1 << 63)}", "B bind 0 8 1 1 _symbol 0 #{(1 << 63) - 1}"])
add.call('apple-addend', 'bind', prefix + b(0x60) + uleb((1 << 64) - 4) + b(0x90, 0), ['B bind 0 0 1 1 _symbol 0 -4'])
add.call('backward-bind', 'bind', prefix + b(0x70, 24, 0xa0) + uleb((1 << 64) - 24) + b(0x90, 0),
	['B bind 0 24 1 1 _symbol 0 0', 'B bind 0 8 1 1 _symbol 0 0'])
add.call('backward-repeat', 'bind', prefix + b(0x70, 24, 0xc0, 2) + uleb((1 << 64) - 24) + b(0),
	['B bind 0 24 1 1 _symbol 0 0', 'B bind 0 8 1 1 _symbol 0 0'])
add.call('bad-backward-repeat', 'bind', prefix + b(0x70, 24, 0xc0, 3) + uleb((1 << 64) - 24) + b(0), nil)
add.call('zero-stride', 'bind', prefix + b(0xc0, 2) + uleb((1 << 64) - 8) + b(0),
	['B bind 0 0 1 1 _symbol 0 0', 'B bind 0 0 1 1 _symbol 0 0'])
add.call('unsigned-binding', 'bind', b(0x11, 0x40) + "_wide\0" + b(0x51, 0x70) + uleb(maximum - 8) + b(0x90, 0),
	["B bind 0 #{maximum - 8} 1 1 _wide 0 0"], [maximum])
weak = b(0x48) + "_strong\0" + b(0x40) + "_weak\0" + b(0x70, 0, 0x90, 0x60, 0x7f, 0x90, 0)
add.call('weak-markers', 'weak-bind', weak, ['B weak-bind 0 0 1 -3 _weak 0 0', 'B weak-bind 0 8 1 -3 _weak 0 -1', 'S _strong'])
add.call('strong-only', 'weak-bind', b(0x48) + "_strong\0" + b(0), ['S _strong'], [0], 0, 1)
lazy = b(0x11, 0x40) + "_lazy\0" + b(0x70, 0, 0x90, 0, 0x90, 0, 0, 0)
add.call('lazy-state', 'lazy-bind', lazy, ['B lazy-bind 0 0 1 1 _lazy 0 0', 'B lazy-bind 0 8 1 1 _lazy 0 0'])
%w[rebase bind weak-bind lazy-bind].each { |stream| add.call('empty-' + stream, stream, '', []) }
{
	'unknown-rebase' => b(0x90, 0), 'rebase-no-type' => b(0x20, 0, 0x51, 0),
	'rebase-no-segment' => b(0x11, 0x51, 0), 'rebase-type' => b(0x14, 0),
	'rebase-segment' => b(0x11, 0x22, 0, 0x51, 0), 'rebase-outside' => b(0x11, 0x20) + uleb(256) + b(0x51, 0),
	'rebase-operand' => b(0x11, 0x20),
	'rebase-padding' => b(0, 1), 'rebase-count' => b(0x11, 0x20, 0, 0x60) + uleb(maximum) + b(0),
	'rebase-run' => b(0x11, 0x20, 0, 0x60) + uleb(33) + b(0),
	'rebase-uleb' => b(0x20) + b(0xff) * 9 + b(2, 0)
}.each { |name, bytes| add.call(name, 'rebase', bytes, nil) }
add.call('record-limit', 'rebase', b(0x11, 0x20, 0, 0x60, 33, 0), nil, [1024], 0, 32)
add.call('post-run-wrap', 'rebase', b(0x11, 0x20) + uleb(maximum - 8) + b(0x70, 1, 0), ["R 0 #{maximum - 8} 1"], [maximum])
add.call('stride-wrap', 'rebase', b(0x11, 0x20, 0, 0x70) + uleb(maximum) + b(0), ['R 0 0 1'])
add.call('advance-wrap', 'rebase', b(0x20) + uleb(maximum) + b(0x41, 0), [])
add.call('negative-limit', 'rebase', '', nil, [0], 0, -1)
{
	'bind-no-ordinal' => b(0x40) + "_s\0" + b(0x51, 0x70, 0, 0x90, 0),
	'bind-no-symbol' => b(0x11, 0x51, 0x70, 0, 0x90, 0),
	'bind-no-type' => b(0x11, 0x40) + "_s\0" + b(0x70, 0, 0x90, 0),
	'bind-no-segment' => b(0x11, 0x40) + "_s\0" + b(0x51, 0x90, 0),
	'bind-ordinal' => b(0x20, 33, 0), 'bind-special' => b(0x3c, 0),
	'bind-empty-symbol' => b(0x40, 0, 0), 'bind-flags' => b(0x42) + "_s\0" + b(0),
	'bind-string' => b(0x40) + '_unterminated', 'bind-type' => b(0x54, 0),
	'bind-threaded' => b(0xd0, 0, 0), 'bind-unknown' => b(0xe0, 0),
	'bind-padding' => b(0, 0x11), 'bind-unterminated' => prefix + b(0x90),
	'bind-count' => prefix + b(0xc0) + uleb(maximum) + b(0, 0),
	'bind-sleb-overflow' => prefix + b(0x60) + b(0x80) * 9 + b(2, 0x90, 0),
	'bind-sleb-continued' => prefix + b(0x60) + b(0x80) * 10 + b(0x90, 0),
	'bind-sleb-truncated' => prefix + b(0x60, 0x80)
}.each { |name, bytes| add.call(name, 'bind', bytes, nil) }
add.call('negative-dylibs', 'bind', '', nil, [0], -1)
add.call('weak-ordinal', 'weak-bind', b(0x11, 0), nil)
add.call('weak-limit', 'weak-bind', weak, nil, [256], 0, 1)
add.call('strong-limit', 'weak-bind', b(0x48) + "_s\0" + b(0), nil, [0], 0, 0)
add.call('lazy-type', 'lazy-bind', b(0x51, 0), nil)
add.call('lazy-repeat', 'lazy-bind', lazy[0...-4] + b(0xc0, 1, 0, 0), nil)
File.write(File.join(directory, 'cases'), cases.join("\n") + "\n")
File.write(File.join(directory, 'expected'), expected.join("\n") + "\n")
