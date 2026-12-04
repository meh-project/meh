# Assemble unchanged helper bodies with named dispatch and shared C declarations.
root, stdlib, *cases = ARGV
seen = {}
cases.each do |name|
	functions = case name
	when 'quick_match'
		[['compress/deflate/deflate.meh', 'QuickMatch', 'sampler0']]
	when 'match_length'
		[['compress/deflate/match.meh', 'MatchLenRaw', 'matchLength0']]
	when 'match_insert'
		%w[MatchHashShort MatchHashLong MatchInsert MatchInsertRange].map { |fn| ['compress/deflate/tokens.meh', fn, fn] }
	else
		[]
	end
	functions.each do |path, function, replacement|
		source = File.read(File.join(stdlib, path))[/^fn #{function}\(.*?^\}/m]
		abort "missing #{function}" unless source
		puts "@unsafe\n#{source.sub(/^fn \w+\(/, "fn #{replacement}(")}\n"
	end
	fixture = name == 'quick_match' ? 'quick_match_reference' : name
	source = File.read(File.join(root, 'tests/gzip', "#{fixture}.meh"))
	abort "main missing in #{fixture}" unless source.include?('fn main()')
	source = source.sub('fn main()', "fn run_#{name}()")
	source.each_line do |line|
		if line.start_with?('@impl ', 'extern fn ')
			next if seen[line]
			seen[line] = true
		end
		print line
	end
	puts
end
puts 'fn runChecks() {'
puts 'if len(argv) != 1 { eprintln("one helper case required"); exit(2) }'
cases.each { |name| puts "if argv[0] == \"#{name}\" { run_#{name}(); ret }" }
puts 'eprintln("unknown helper case: {}", argv[0]); exit(2)'
puts '}'
puts 'fn main() { runChecks() }'
