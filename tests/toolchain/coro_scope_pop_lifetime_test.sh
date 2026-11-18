#!/usr/bin/env bash
# Check the real pop implementation's chain at every join/wait boundary.
# Mock frees record addresses without dereferencing genuinely freed storage.
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$(CDPATH= cd -- "$(dirname -- "$compiler")" && pwd)/$(basename "$compiler")
stdlib=$(CDPATH= cd -- "$stdlib" && pwd)
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-scope-pop.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'scope pop artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
scope_source="$stdlib/runtime/coro_scope.meh"
if [[ ! -f "$scope_source" ]]; then scope_source="$stdlib/runtime/coro.meh"; fi
perl -0777 - "$scope_source" "$stdlib/runtime/coro_exec.meh" > "$tmp/functions.meh" <<'PERL'
use strict; use warnings;
open my $in, '<', $ARGV[0] or die $!; local $/; my $source = <$in>;
my @constants = $source =~ /^(const CoroScope\w+:.*)$/mg;
@constants or die "scope constants missing\n";
print join("\n", @constants), "\n";
my ($pop) = $source =~ /^(fn coroScopePop\(\).*?^\})/ms;
defined $pop or die "scope pop missing\n";
$pop =~ s/\bcoroScope/probeScope/g;
$pop =~ s/\brawFree\(/probeFree(/g;
$pop =~ s/\bjoin\(/probeJoin(/g;
print $pop, "\n";
open my $layout_in, '<', $ARGV[1] or die $!; my $layout = <$layout_in>;
my ($descriptor) = $layout =~ /^(const CoroDescriptorScopeGroupOffset:.*)$/m;
defined $descriptor or die "scope descriptor offset missing\n";
print $descriptor, "\n";
for my $name (qw(coroScopeGroupFinish coroScopeGroupComplete coroScopeGroupFinishWake)) {
 my ($body) = $source =~ /^(fn $name\(.*?^\})/ms;
 defined $body or die "$name missing\n";
 $body =~ s/\bcoroScope/completionScope/g;
 $body =~ s/\bcoroCounts/completionCounts/g;
 $body =~ s/\bcoroTryWake/completionTryWake/g;
 print $body, "\n";
 if ($name eq 'coroScopeGroupFinish') {
  $body =~ s/^fn completionScopeGroupFinish\(/fn completionOldScopeGroupFinish(/m == 1 or die "finish name changed\n";
  $body =~ s/^\tcompletionScopeGroupComplete\(group\)\n//m == 1 or die "scope completion missing\n";
  $body =~ s/(\tcompletionCountsDelta\(-1, 0\)\n)/$1\tcompletionScopeGroupComplete(group)\n/ == 1 or die "live publication missing\n";
  print $body, "\n";
 }
}
# Mutate only the head advance in the disposable extracted implementation.
# The negative control must expose stale storage at later join/wait boundaries.
$pop =~ s/^fn probeScopePop\(/fn probeOldScopePop(/m == 1 or die "pop name changed\n";
$pop =~ s/^\t\trawStorePtr\(frame, CoroScopeFirstBlockOffset, next\)\n//m == 1 or die "head unlink missing\n";
print $pop, "\n";
PERL
cat "$tmp/functions.meh" "$root/tests/toolchain/fixtures/coro_scope_pop_lifetime.meh" | \
	perl -pe 's/\bCoroScope/probeScope/g' | awk '/^fn / {print "@unsafe"} {print}' > "$tmp/main.meh"
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS MEH_MEMORY_STATS
pipeline=''
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) pipeline=neon ;; esac
for backend in native llvm; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	if ! MEH_BACKEND=$selected MEH_ARM64_PIPELINE=$pipeline MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full \
		--static-runtime --static-stdlib -Obalanced --force -o "$tmp/$backend" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; exit 1
	fi
	if ! MEHPROCS=1 MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/$backend" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2; exit 1
	fi
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
	cmp "$tmp/expected.stderr" "$tmp/$backend.stderr"
	[[ $(wc -l < "$tmp/$backend.stdout") -eq 12 ]]
	status=0
	"$timeout_bin" -k 5 30 "$tmp/$backend" old-completion > "$tmp/$backend.negative.log" 2>&1 || status=$?
	[[ $status -eq 31 ]] || { cat "$tmp/$backend.negative.log" >&2; printf 'Unsafe scope completion returned %s, expected 31\n' "$status" >&2; exit 1; }
done
cmp "$tmp/native.stdout" "$tmp/llvm.stdout"
cat "$tmp/native.stdout"
echo 'scope lifetime: native/LLVM pop chains, completion publication, negative controls and zero leaks passed'
