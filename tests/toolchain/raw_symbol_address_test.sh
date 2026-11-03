#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
compiler=${1:?usage: raw_symbol_address_test.sh COMPILER STDLIB}
stdlib=${2:?usage: raw_symbol_address_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
limit=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-raw-symbol.XXXXXX)
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Raw symbol artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/source"
cp -R "$root/tests/toolchain/fixtures/raw_symbol_address/." "$tmp/source/"
MACOSX_DEPLOYMENT_TARGET=15.0 /usr/bin/as -arch arm64 -o "$tmp/reference.o" "$tmp/source/reference.s"
# Keep the independent object outside source discovery; it is linked once.
rm "$tmp/source/reference.s"
cat > "$tmp/source/mehkfile" <<EOF
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/raw-symbol")
	b = p.Binary("raw-symbol")
	b.Source("main.meh")
	b.LinkFlags("release", "$tmp/reference.o")
	mehk.AddProject(p)
}
EOF
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/reference.o" >> "$tmp/frozen.sha256"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for backend in native llvm; do
	selection=; linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=/usr/bin/ld; fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$linker" --force -o "$tmp/program" > "$tmp/$backend.build.log" 2>&1; then cat "$tmp/$backend.build.log" >&2; exit 1; fi
	"$limit" -k 2 10 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr"
	[ ! -s "$tmp/stdout" ] && [ ! -s "$tmp/stderr" ]
	rm "$tmp/program"
	printf 'Raw function and data symbols: %s passed\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
