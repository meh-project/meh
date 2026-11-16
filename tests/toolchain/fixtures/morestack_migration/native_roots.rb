require 'fileutils'
stdlib, output = ARGV
abort 'usage: native_roots.rb STDLIB OUTPUT' unless stdlib && output
source = File.read("#{stdlib}/runtime/coro_exec.meh")
target = File.read("#{stdlib}/runtime/syscall_linux_x86_64.meh")
constants = {}
%w[CoroExecRootsOffset CoroExecSize CoroDescriptorChannelCleanupOffset].each do |name|
	text = name == 'CoroDescriptorChannelCleanupOffset' ? source : target
	value = text[/^const #{name}:int64 = (\d+)$/, 1] or abort "missing #{name}"
	constants[name] = Integer(value)
end
program = "extern fn meh_tls_coro_get() uint64\nextern fn meh_relocate_address(address:uint64,delta:int64) uint64\n"
constants.each { |name, value| program << "const #{name}:int64=#{value}\n" }
suffixes = %w[Push Pop Relocate]
suffixes << 'Resume' if ARGV[2] == 'resume'
suffixes.each do |suffix|
	name = "coroRoots#{suffix}"
	body = source[/^fn #{name}\(.*?^}/m] or abort "missing #{name}"
	program << '@unsafe ' + body.sub("fn #{name}(", "fn Root#{suffix}(") + "\n"
end
FileUtils.mkdir_p("#{output}/rootabi")
File.write("#{output}/rootabi/main.meh", program)
File.write("#{output}/root_layout.h", "#define FRAME_ROOTS_CONTROL 1\n" +
	"#define ROOT_OFFSET #{constants.fetch('CoroExecRootsOffset')}\n" +
	"#define EXEC_SIZE #{constants.fetch('CoroExecSize')}\n" +
	"#define CORO_SIZE #{constants.fetch('CoroDescriptorChannelCleanupOffset') + 8}\n")
