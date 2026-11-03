#!/usr/bin/env bash
# Compare the shared production sampler with a byte-by-byte reference, including
# their table contents so skipped/repeated positions cannot hide behind a hit.
set -euo pipefail
compiler=${1:?compiler path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
work=$(mktemp -d /tmp/meh-quick-match.XXXXXX)
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$work"; else echo "quick match artefacts: $work" >&2; fi
}
trap cleanup EXIT
perl -0777 - "$root/stdlib/deflate/deflate.meh" > "$work/main.meh" <<'PERL'
use strict; use warnings;
for my $i (0 .. 0) {
	open my $in, '<', $ARGV[$i] or die $!;
	local $/; my $source = <$in>;
	my ($function) = $source =~ /^(fn QuickMatch\(.*?^\})/ms;
	defined $function or die "sampler missing\n";
	$function =~ s/^fn \w+\(/fn sampler$i(/;
	print "\@unsafe\n$function\n";
}
PERL
cat "$root/tests/gzip/quick_match_reference.meh" >> "$work/main.meh"
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in native llvm; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	if ! MEH_BACKEND=$selected MEH_CACHE_DIR="$work/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$work/main.meh" --stdlib "$root/stdlib" --runtime full \
		--static-runtime --static-stdlib --opt=balanced --force -o "$work/$backend" > "$work/$backend.build.log" 2>&1; then
		cat "$work/$backend.build.log" >&2; exit 1
	fi
	"$timeout_bin" -k 5 60 "$work/$backend"
done
