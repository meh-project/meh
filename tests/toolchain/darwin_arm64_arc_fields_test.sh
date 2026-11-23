#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 77 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] || { printf 'ARC controls require timeout\n' >&2; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-arc.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARC artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
source="$root/tests/toolchain/fixtures/darwin_arm64_arc_fields/main.meh"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$work/leak-expected"
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
execute() {
 run env MEH_LEAK=1 "$timeout" -k 5 30 "$work/programme" "$@"
 cmp "$work/leak-expected" "$work/command.log"
}
bounds() {
 result=0
 env MEH_LEAK=0 "$timeout" -k 5 30 ruby -e 'system(*ARGV); s=$?; exit(s.signaled? ? 128+s.termsig : s.exitstatus)' "$work/programme" bounds > "$work/bounds.stdout" 2> "$work/bounds.stderr" || result=$?
 if [ "$result" != 134 ] || [ -s "$work/bounds.stdout" ] || ! grep -Fq 'runtime: list index 1 out of range (length 1)' "$work/bounds.stderr"; then
  cat "$work/bounds.stdout" "$work/bounds.stderr" >&2
  printf 'ARC bounds control failed: status %s\n' "$result" >&2; exit 1
 fi
}
for mode in neon locals stack legacy; do
 run env MEH_BACKEND= MEH_ARM64_PIPELINE="$mode" MEH_CACHE_DIR="$work/cache" "$timeout" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --strip never --force -o "$work/programme"
 execute
 execute effects
 bounds
 run ruby - "$work/programme" "$mode" <<'RUBY'
text=IO.popen(['otool','-tvV',ARGV[0]], &:read)
abort 'could not disassemble ARC control' unless $?.success?
expected=%w[neon locals].include?(ARGV[1]) ? 0 : 4
{'Quad'=>expected,'Computed'=>expected/4,'Effect'=>1,'GlobalRead'=>1}.each do |name,count|
 marker="_#{name}:\n"
 abort "missing #{name}" unless text.include?(marker)
 body=text.split(marker,2)[1].split(/^_[^\s:]+:\s*$/,2)[0]
 %w[Retain Release].each do |operation|
  actual=body.scan(/\bbl\s+_mehfn\.list#{operation}\b/).length
  abort "#{name}: expected #{count} list#{operation}, got #{actual}" unless actual==count
 end
end
RUBY
 printf 'PASS native list-field borrowing, effectful fallback, bounds-preserving reads and stores: %s\n' "$mode"
done
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ]; then
	run env MEH_BACKEND=llvm MEH_CACHE_DIR="$work/llvm-cache" "$timeout" -k 5 90 "$MEH_TEST_LLVM_COMPILER" build "$source" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$work/programme"
	execute
	execute effects
	bounds
	printf 'PASS LLVM list-field reads, replacement and bounds semantic controls\n'
fi
