#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: resolver_callers_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-resolver-callers.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Resolver caller artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -R "$stdlib" "$tmp/stdlib"
cp "$root/stdlib/net/resolver/resolver.meh" "$tmp/stdlib/net/resolver/resolver.meh"
cp "$root/tests/toolchain/resolver_wire.meh" "$tmp/wire.meh"
cp "$root/tests/toolchain/fixtures/resolver_callers.meh" "$tmp/main.meh"
export MEH_CACHE_DIR="$tmp/cache"
# First retain the existing packet/numeric controls with real dependencies.
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" test "$tmp/wire.meh" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --workers 2 > "$tmp/wire-$backend.log" 2>&1; then cat "$tmp/wire-$backend.log" >&2; exit 1; fi
	for name in testResolverNames testResolverResponses testResolverNumericBoundaries; do
		if ! grep -Fq "ok $name" "$tmp/wire-$backend.log"; then cat "$tmp/wire-$backend.log" >&2; exit 1; fi
	done
done
# Replace dependency calls only. Keep the actual resolver and DNS caller logic.
sed -e '/^fn /!s/resolverNumeric(/resolverCallerNumeric(/g' \
	-e '/^fn /!s/resolverHosts(/resolverCallerHosts(/g' \
	-e '/^fn /!s/resolverServers(/resolverCallerServers(/g' \
	-e '/^fn /!s/resolverSearchDomains(/resolverCallerDomains(/g' \
	-e 's/socket.OpenDatagram(/resolverCallerOpenDatagram(/g' \
	-e '/^fn /!s/dnsQueryTCP(/resolverCallerTCP(/g' \
	-e '/^fn /!s/dnsQuery(/resolverCallerDNSQuery(/g' \
	"$tmp/stdlib/net/resolver/resolver.meh" > "$tmp/resolver.meh"
mv "$tmp/resolver.meh" "$tmp/stdlib/net/resolver/resolver.meh"
cp "$root/tests/toolchain/fixtures/resolver_callers_probe.meh" "$tmp/stdlib/net/resolver/"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok resolver caller contracts (66 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	cat "$tmp/run.log"
	rm "$tmp/test"
	printf 'Resolver callers and existing wire controls: %s passed\n' "$backend"
done
