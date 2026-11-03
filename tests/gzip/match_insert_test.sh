#!/usr/bin/env bash
# Compare production range insertion with an independent single-byte reference.
set -euo pipefail
compiler=${1:?compiler path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
work=$(mktemp -d /tmp/meh-match-insert.XXXXXX)
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$work"; else echo "match insert artefacts: $work" >&2; fi
}
trap cleanup EXIT
cp "$root/tests/gzip/guard.c" "$work/guard.c"
ruby - "$root/stdlib/deflate/tokens.meh" > "$work/main.meh" <<'RUBY'
source = File.read(ARGV.fetch(0))
%w[MatchHashShort MatchHashLong MatchInsert MatchInsertRange].each do |name|
 function = source[/^fn #{name}\(.*?^\}/m]
 abort "missing #{name}" unless function
 puts "@unsafe\n#{function}\n"
end
RUBY
cat "$root/tests/gzip/match_insert.meh" >> "$work/main.meh"
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in native llvm; do
	selected=''; if [[ $backend == llvm ]]; then selected=llvm; fi
	if ! MEH_BACKEND=$selected MEH_CACHE_DIR="$work/cache" "$timeout_bin" -k 5 240 \
		"$compiler" build "$work/main.meh" --stdlib "$root/stdlib" --runtime full \
		--static-runtime --static-stdlib --opt=balanced --force -o "$work/$backend" > "$work/$backend.build.log" 2>&1; then
		cat "$work/$backend.build.log" >&2; exit 1
	fi
	MEH_LEAK=1 "$timeout_bin" -k 5 120 "$work/$backend" > "$work/$backend.stdout" 2> "$work/$backend.stderr"
	printf 'match insert: 3072 guarded ranges and complete tables passed\n' | cmp - "$work/$backend.stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$work/$backend.stderr"
	cat "$work/$backend.stdout"
done
