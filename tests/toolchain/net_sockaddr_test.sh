#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: net_sockaddr_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-net-sockaddr.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Net sockaddr artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/net_sockaddr.meh" "$tmp/unit/main.meh"
# Exercise the real decoder on allocated memory, with explicit synthetic ABI
# constants. No socket, system configuration or network operation is involved.
ruby - "$root/stdlib/runtime/syscall_net.meh" "$tmp/unit/production.meh" <<'RUBY'
source = File.read(ARGV[0])
names = %w[syscallNetSockaddrHost syscallNetDecimal syscallNetIPv4 syscallNetHexDigit syscallNetIPv6]
function = names.map do |name|
	matches = source.scan(/^fn #{name}\([^\n]*\n\{\n.*?^\}/m)
	abort "expected one #{name}" unless matches.length == 1
	"@unsafe\n" + matches.first
end.join("\n\n")
names.each { |name| function = function.gsub(/\b#{name}\b/, name.sub('syscallNet', 'audit')) }
%w[NetSockaddrFamilyOffset NetAfUnix NetAfInet NetAfInet6 NetUnixPathMax NetUnixPathOffset].each do |constant|
	function = function.gsub(/\b#{constant}\b/, "Audit#{constant}")
end
File.write(ARGV[1], function + "\n")
RUBY
ruby - "$root/tests/toolchain/net_ippkg.meh" "$tmp/unit/literals.meh" <<'RUBY'
function = File.read(ARGV[0])[/^fn netIPLiteralCases\([^\n]*\n\{\n.*?^\}/m]
abort 'expected shared IP literal vectors' unless function
File.write(ARGV[1], function + "\n")
RUBY
CGO_ENABLED=0 GOCACHE="$tmp/go-cache" "$timeout" -k 5 60 go build -o "$tmp/reference" "$root/tests/toolchain/net_socket_reference.go"
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! NET_SOCKET_REFERENCE="$tmp/$backend.tsv" MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok net extracted sockaddr (202 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	"$tmp/reference" "$tmp/$backend.tsv"
	rm "$tmp/test"
	printf 'Net sockaddr: %s passed (202 checks, 132 reference vectors, zero leaks)\n' "$backend"
done
