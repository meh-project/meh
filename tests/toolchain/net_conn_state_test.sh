#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: net_conn_state_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-net-conn-state.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Net connection state artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/net_conn_state/main.meh" "$tmp/unit/main.meh"
# Copy the real classes and dial wrappers, changing only dependency names.
ruby - "$root/stdlib/net" "$tmp/unit/production.meh" <<'RUBY'
source = %w[net conn listener unix].map { |name| File.read("#{ARGV[0]}/#{name}.meh") }.join("\n")
classes = %w[Conn Listener].map do |name|
	source[/^class #{name}\n\{.*?^\}/m] or abort "net #{name} was not found"
end.join("\n\n")
%w[DialTimeout DialUnix].each do |name|
	function = source[/^fn #{name}\(.*?^\}/m]
	abort "net #{name} was not found" unless function
	classes += "\n" + function + "\n"
end
{
	'os.Read(' => 'auditRead(', 'os.Write(' => 'auditWrite(', 'os.WriteStr(' => 'auditWriteStr(',
	'os.Close(' => 'auditClose(', 'os.Remove(' => 'auditRemove(',
	'syscallNetTimeoutMillis(' => 'auditTimeoutMillis(', 'syscallNetTimeout(' => 'auditTimeout(',
	'syscallNetShutdown(' => 'auditShutdown(', 'syscallNetLocalAddress(' => 'auditAddress(',
	'syscallNetPeerAddress(' => 'auditAddress(', 'syscallNetAccept(' => 'auditAccept(',
	'DialFd(' => 'auditDialFd(', 'syscallNetConnectUnix(' => 'auditConnectUnix(',
	'syscallError(' => 'auditError(',
	'clock()' => 'auditClock()'
}.each { |dependency, spy| classes = classes.gsub(dependency, spy) }
File.write(ARGV[1], classes)
RUBY
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok net extracted connection state (102 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
	printf 'Net connection state: %s passed (102 checks, zero leaks)\n' "$backend"
done
