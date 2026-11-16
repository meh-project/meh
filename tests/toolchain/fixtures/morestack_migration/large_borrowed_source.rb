path = ARGV.fetch(0)
source = File.read(path)
locals = (0...96).map { |i| "\tp#{i}=n+int64(#{i})\n" }.join
sum = (0...96).map { |i| "p#{i}" }.join('+')
guard = "\tif #{sum}!=n*int64(96)+int64(4560) { ret 0 }\n"
abort 'missing borrowed aliases' unless source.sub!("ownedAlias=item; borrowedAlias:borrow[OwnedNode]=item\n", "\\0" + locals)
abort 'missing live alias return' unless source.sub!("\tret value+uint64(ownedAlias.value+borrowedAlias.value)", guard + "\\0")
File.write(path, source)
