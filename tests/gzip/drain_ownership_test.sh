#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: drain_ownership_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-drain-ownership.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Drain ownership artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# Instrument only explicit raw-buffer ownership in copies of the real helpers.
ruby - "$root/stdlib/compress/deflate/match.meh" "$root/stdlib/compress/deflate/match.meh" > "$tmp/main.meh" <<'RUBY'
ARGV.each_with_index do |path, index|
  name = 'BitWriter'
  source = File.read(path)[/^class #{name}\n\{.*?^\}/m] or abort "missing #{name}"
  source = source.gsub(/^\tfn (\w+)\(.*?^\t\}/m) { |method| %w[init deinit drain].include?($1) ? method : '' }
  puts source.sub("class #{name}", "class ProbeWriter#{index}").gsub('new buffer(', 'trackedBuffer(').gsub('free(self.out)', 'releaseBuffer(self.out)').gsub('dfdeflateMehLiteralStdlibGzipMatchMeh001', '"gzip: destination made no progress"')
end
RUBY
cat "$root/tests/gzip/drain_ownership.meh" >> "$tmp/main.meh"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 2 90 "$compiler" build "$tmp/main.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" \
		> "$tmp/$backend-build.log" 2>&1 || { cat "$tmp/$backend-build.log" >&2; exit 1; }
	"$timeout" -k 2 10 "$tmp/check" > "$tmp/$backend.log" 2>&1 || { cat "$tmp/$backend.log" >&2; exit 1; }
	cat "$tmp/$backend.log"
done
