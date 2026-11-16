#!/bin/sh
set -eu
compiler=${1:?usage: aggregate_embed_test.sh COMPILER STDLIB}
stdlib=${2:?usage: aggregate_embed_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-aggregate-embed.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$work";
	else printf 'Aggregate embed artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/source"
# Each asset fits the standard whole-file bound; their combined object does not.
# Sparse inputs keep the fixture small, with distinct edge bytes to check payloads.
ruby - "$work/source" <<'RUBY'
%w[a b].each_with_index do |name, index|
	File.open("#{ARGV.fetch(0)}/#{name}.bin", 'wb') do |file|
		file.truncate(33 * 1024 * 1024)
		file.seek(0); file.write((index + 1).chr)
		file.seek(-1, IO::SEEK_END); file.write((index + 3).chr)
	end
end
RUBY
cat > "$work/source/main.meh" <<'MEH'
@inc embed
@embed compression "none"
@embed "a.bin"
@embed "b.bin"
fn main() int64
{
	a,e=embed.ReadfileBytes("a.bin"); if e!=nil { eprintln(e.str()); ret 1 }
	b,e=embed.ReadfileBytes("b.bin"); if e!=nil { eprintln(e.str()); ret 1 }
	if len(a)!=34603008 or len(b)!=34603008 { ret 2 }
	if a[0]!=1 or a[len(a)-1]!=3 or b[0]!=2 or b[len(b)-1]!=4 { ret 3 }
	ret 0
}
MEH
export MEH_CACHE_DIR="$work/cache"
if ! "$compiler" build "$work/source/main.meh" --stdlib "$stdlib" --static --force -o "$work/check" > "$work/build.log" 2>&1; then
	cat "$work/build.log" >&2; exit 1
fi
"$work/check"
printf 'Aggregate embeds: two 33 MiB assets retain lengths and payloads\n'
