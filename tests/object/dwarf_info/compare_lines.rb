require 'pathname'
reference, inspection, llvm, api = ARGV
expected = File.readlines(reference)
# Reconstruct paths from LLVM's independently decoded tables and the CU's
# compilation directory from Go. Go's v5 path joining mishandles both absolute
# filenames and relative filenames using directory zero. LLVM quotes byte
# strings with C escapes, including octal UTF-8 bytes.
def llvm_string(value)
  value.b.gsub(/\\([0-7]{1,3}|x[0-9a-fA-F]{2}|.)/m) do
    escape = Regexp.last_match(1)
    if escape.match?(/\A[0-7]/)
      escape.to_i(8).chr
    elsif escape.start_with?('x')
      escape[1..].to_i(16).chr
    else
      { 'n' => "\n", 'r' => "\r", 't' => "\t", '"' => '"', '\\' => '\\' }.fetch(escape) { abort "unknown LLVM string escape: #{escape}" }
    end
  end
end

def source_join(directory, name)
  return name if directory.empty? || Pathname.new(name).absolute?
  "#{directory}/#{name}"
end

tables = {}; table = nil; file = nil
File.foreach(llvm) do |line|
  if (m = line.match(/^debug_line\[0x([0-9a-f]+)\]/))
    table = { files: {}, directories: {} }; tables[m[1].to_i(16)] = table; file = nil
  elsif table && (m = line.match(/^\s+version:\s+(\d+)/))
    table[:version] = m[1].to_i
  elsif table && (m = line.match(/^include_directories\[\s*(\d+)\] = "(.*)"/))
    table[:directories][m[1].to_i] = llvm_string(m[2])
  elsif table && (m = line.match(/^file_names\[\s*(\d+)\]:/))
    file = {}; table[:files][m[1].to_i] = file
  elsif file && (m = line.match(/^\s+name: "(.*)"/))
    file[:name] = llvm_string(m[1])
  elsif file && (m = line.match(/^\s+dir_index:\s+(\d+)/))
    file[:directory] = m[1].to_i
  end
end
contexts = {}
expected.each do |line|
  v = line.split
  contexts[v[1]] = [v[2].to_i, v[3] ? [v[3]].pack('H*') : ''] if v[0] == 'T'
end
expected = expected.reject { |line| line.start_with?('T ') }.map do |line|
  if line.start_with?('F ', 'R ')
    values = line.split; index = values[0] == 'F' ? values[2].to_i : values[4].to_i
    offset, directory = contexts.fetch(values[1]); table = tables.fetch(offset)
    raw = table[:files][index]
    if raw
      base = directory
      if raw[:directory] && (table[:version] >= 5 || raw[:directory] != 0)
        base = source_join(directory, table[:directories].fetch(raw[:directory]))
      end
      values[-1] = source_join(base, raw.fetch(:name)).unpack1('H*')
      line = values.join(' ') + "\n"
    elsif table[:version] >= 5
      abort "missing independent LLVM file #{index} in table #{offset}"
    end
  end
  line
end
if api
  actual = File.readlines(inspection)
else
  contexts = {}
  rows = Hash.new { |h,k| h[k] = [] }
  actual = []
  File.foreach(inspection) do |line|
    v = line.scan(/([\w-]+)=([^\s]*)/).to_h
    if line.start_with?('dwarf-line-context: ')
      contexts[v['unit']] = v['table']
    elsif line.start_with?('dwarf-line: ')
      row = if v['end-sequence'] == 'true'
        "E UNIT #{v['address']}\n"
      else
        "L UNIT #{%w[address operation file line column statement basic-block prologue-end epilogue-begin isa discriminator].map { |k| v[k] }.join(' ')}\n"
      end
      rows[v['table']] << row
    elsif line.start_with?('dwarf-source: ')
      actual << "R #{v['unit']} #{v['die']} #{v['attribute']} #{v['file']} #{v['path-hex']}\n"
    end
  end
  contexts.each { |unit, table| rows[table].each { |row| actual << row.sub('UNIT', unit) } }
  expected = expected.reject { |line| line.start_with?('F ') }
end
normalise = lambda do |lines|
  lines.map do |line|
    if line.start_with?('F ', 'R ')
      values = line.split
      path = [values[-1]].pack('H*')
      values[-1] = Pathname.new(path).cleanpath.to_s.unpack1('H*')
      values.join(' ') + "\n"
    else
      line
    end
  end
end
expected = normalise.call(expected)
actual = normalise.call(actual)
rows = lambda { |lines| lines.select { |line| line.start_with?('L ', 'E ') } }
metadata = lambda { |lines| lines.reject { |line| line.start_with?('L ', 'E ') }.sort }
abort "line/source mismatch:\n#{(expected-actual).first(10).join}#{(actual-expected).first(10).join}" unless rows.call(actual) == rows.call(expected) && metadata.call(actual) == metadata.call(expected) && actual.any? { |r| r.start_with?('L ') }
