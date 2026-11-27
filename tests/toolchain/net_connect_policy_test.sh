#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: net_connect_policy_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-net-connect-policy.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Net connect policy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/net_connect_policy.meh" "$tmp/unit/main.meh"
# Keep production control flow and timeout arithmetic; replace only dependencies.
ruby - "$root/stdlib/runtime/syscall_net.meh" "$root/stdlib/runtime/net_platform.meh" "$tmp/unit/production.meh" <<'RUBY'
source = File.read(ARGV[0]) + "\n" + File.read(ARGV[1])
functions = %w[syscallNetTimeout syscallNetConnectType syscallNetConnect syscallNetConnectUnix netPlatformConnect].map do |name|
	pattern = /^fn #{name}\([^\n]*\n\{\n.*?^\}/m
	matches = source.scan(pattern)
	abort "expected one #{name}" unless matches.length == 1
	matches.first
end.join("\n\n")
{
	'syscallNetTimeoutMillis' => 'auditTimeoutMillis', 'syscallNetTimeout' => 'auditTimeout',
	'syscallNetConnectType' => 'auditConnectType', 'syscallNetConnectUnix' => 'auditConnectUnix',
	'syscallNetConnect' => 'auditConnect', 'syscallNetUnixAddress' => 'auditUnixAddress',
	'syscallNetAddress' => 'auditAddress', 'syscallNetSocketType' => 'auditSocket',
	'rawFree' => 'auditFree', 'syscallClose' => 'auditClose', 'syscall' => 'auditSyscall',
	'NetSockStream' => 'AuditStream', 'NetAfUnix' => 'AuditUnix', 'SyscallConnect' => 'AuditConnectOperation'
}.each { |dependency, spy| functions = functions.gsub(/\b#{dependency}\b/, spy) }
File.write(ARGV[2], functions + "\n")
RUBY
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok net extracted connect policy (201 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	rm "$tmp/test"
	printf 'Net connect policy: %s passed (201 checks, zero leaks)\n' "$backend"
done
