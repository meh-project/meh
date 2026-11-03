#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
tmp=$(mktemp -d /tmp/meh-metadata-time.XXXXXX)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
# Exercise the actual Meh helper independently of a filesystem's timestamp
# range. This replaces the earlier C/UBSan extraction test after the C removal.
ruby - "$root/stdlib/os/metadata.meh" > "$tmp/main.meh" <<'RUBY'
source = File.read(ARGV.fetch(0))
helper = source.match(/^fn osFileInfoNanoseconds\([^\n]*\) int64\n\{\n.*?^\}/m)
abort 'metadata timestamp helper not found' unless helper
puts helper[0]
puts <<~MEH
fn checkTime(seconds:int64, nanoseconds:int64, expected:int64)
{
	actual = osFileInfoNanoseconds(seconds, nanoseconds)
	if actual != expected
	{
		eprintln("timestamp ({}, {}): got {}, expected {}", seconds, nanoseconds, actual, expected)
		exit(1)
	}
}
fn main()
{
MEH
maximum = (1 << 63) - 1
minimum = -(1 << 63)
cases = [
	[0, 0, 0], [0, 1, 1], [0, 999999999, 999999999],
	[1, 0, 1000000000], [-1, 0, -1000000000],
	[-1, 999999999, -1], [-2, 1, -1999999999],
	[9223372036, 0, 9223372036000000000],
	[9223372036, 854775806, maximum-1],
	[9223372036, 854775807, maximum],
	[9223372036, 854775808, maximum],
	[9223372037, 0, maximum], [maximum, 999999999, maximum],
	[-9223372036, 0, -9223372036000000000],
	[-9223372037, 145224191, minimum],
	[-9223372037, 145224192, minimum],
	[-9223372037, 145224193, minimum+1],
	[-9223372037, 999999999, -9223372036000000001],
	[-9223372038, 999999999, minimum], [minimum, 0, minimum]
]
literal = ->(value) { value == minimum ? '(-9223372036854775807 - 1)' : value.to_s }
cases.each { |values| puts "\tcheckTime(#{values.map(&literal).join(', ')})" }
puts "\tprintln(\"Metadata timestamps: normal, negative, signed limits and saturation passed\")\n}"
RUBY
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" CC="$tmp/no-c-compiler" CXX="$tmp/no-cxx-compiler" \
	"$compiler" build "$tmp/main.meh" --stdlib "$root/stdlib" \
	--runtime full --static-runtime --static-stdlib -o "$tmp/check" \
	>"$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
"$tmp/check"
