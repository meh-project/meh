#!/usr/bin/env bash
# Check the shared raw matcher, with every short limit ending at a guard page.
set -euo pipefail
compiler=${1:?compiler path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
stdlib=${2:-$root/stdlib}
work=$(mktemp -d /tmp/meh-match-length.XXXXXX)
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$work"; else echo "match length artefacts: $work" >&2; fi
}
trap cleanup EXIT
cp "$root/tests/gzip/guard.c" "$work/guard.c"
perl -0777 - "$stdlib/deflate/match.meh" > "$work/main.meh" <<'PERL'
use strict; use warnings;
for my $i (0 .. 0) {
	open my $in, '<', $ARGV[$i] or die $!;
	local $/; my $source = <$in>;
	my ($function) = $source =~ /^(fn MatchLenRaw\(.*?^\})/ms;
	defined $function or die "matcher missing\n";
	$function =~ s/^fn \w+\(/fn matchLength$i(/;
	print "\@unsafe\n$function\n";
}
PERL
cat "$root/tests/gzip/match_length.meh" >> "$work/main.meh"
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in native llvm; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	if ! MEH_BACKEND=$selected MEH_CACHE_DIR="$work/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$work/main.meh" --stdlib "$stdlib" --runtime full \
		--static-runtime --static-stdlib --opt=balanced --force -o "$work/$backend" > "$work/$backend.build.log" 2>&1; then
		cat "$work/$backend.build.log" >&2; exit 1
	fi
	"$timeout_bin" -k 5 60 "$work/$backend"
done
