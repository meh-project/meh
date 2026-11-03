#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
case "$(uname -s)/$(uname -m)" in
	Darwin/arm64) target=darwin/arm64; prefix=_ ;;
	Linux/aarch64|Linux/arm64) target=linux/arm64; prefix= ;;
	*) echo 'errno alias return: skipped (requires native ARM64)'; exit 0 ;;
esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-errno-return.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
status=0
for platform in freebsd netbsd openbsd; do
	mkdir "$tmp/$platform"
	# Preserve the actual instruction body. Only adapt object directives and
	# symbol names so a native stub can exercise the BSD trampoline's ABI.
	ruby - "$root/stdlib/runtime/asm/errno_alias_${platform}_arm64.s" "$prefix" \
		> "$tmp/$platform/alias.s" <<'RUBY'
s = File.read(ARGV.fetch(0))
prefix = ARGV.fetch(1)
s = s.lines.reject { |line| line.match?(/^\s*\.(?:type|size)\s/) }.join
s = s.gsub('meh_runtime_errno', prefix + 'errno_alias_under_test')
s = s.gsub(/\b__(?:error|errno)\b/, prefix + 'errno_getter_fixture')
puts s
puts prefix + 'errno_getter_fixture:'
puts "\tmov x0, #0x1234\n\tret"
RUBY
	cat > "$tmp/$platform/main.meh" <<EOF_MEH
@asm $target "alias.s"
extern fn errno_alias_under_test() uint64
fn main() int64
{
	if errno_alias_under_test() != uint(0x1234) { ret 1 }
	if errno_alias_under_test() != uint(0x1234) { ret 2 }
	ret 0
}
EOF_MEH
	CC="$tmp/no-c" CXX="$tmp/no-cxx" MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" \
		"$compiler" build "$tmp/$platform/main.meh" --stdlib "$root/stdlib" \
		--runtime none --static-runtime --static-stdlib -o "$tmp/check-$platform" \
		> "$tmp/build-$platform.log" 2>&1 \
		|| { cat "$tmp/build-$platform.log" >&2; exit 1; }
	if perl -e 'alarm 2; exec @ARGV' "$tmp/check-$platform"; then
		echo "errno alias return: $platform passed"
	else
		echo "errno alias return: $platform failed to return to its caller" >&2
		status=1
	fi
done
exit "$status"
