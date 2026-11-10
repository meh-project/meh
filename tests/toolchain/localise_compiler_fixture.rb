# Isolated backend tests use local doubles for compiler and syntax types.
# Rebase references from extracted production functions onto those declarations.
require 'set'

files = Dir.glob(File.join(ARGV.fetch(0), '*.meh'))
names = Set.new
files.each do |path|
	File.foreach(path) do |line|
		match = /^\s*(?:class|struct|enum|interface|fn)\s+(\w+)/.match(line)
		names.add(match[1]) if match
	end
end
files.each do |path|
	source = File.read(path)
	# Skip strings and comments; only qualified identifiers refer to test doubles.
	source = source.gsub(%r{"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/|\b(?:compiler|syntax)\.(\w+)}m) do |token|
		name = Regexp.last_match(1)
		name && names.include?(name) ? name : token
	end
	source = source.lines.reject { |line| line.match?(/^@inc (?:compiler|syntax)\s*$/) }.join
	references = Set.new
	source.scan(%r{"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/|\b(compiler|syntax)\.\w+}m) { |namespace| references.add(namespace[0]) if namespace[0] }
	%w[compiler syntax].each do |namespace|
		included = source.lines.any? { |line| line.match?(/^@inc\s+(?:.*\/)?#{namespace}(?:\.meh)?\s*$/) }
		source = "@inc #{namespace}\n" + source if references.include?(namespace) && !included
	end
	File.write(path, source)
end
