#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
compiler=${1:?compiler executable required}
stdlib=${2:-$root/stdlib}
compiler=$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")
stdlib=$(cd "$stdlib" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-tls-keyshare.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else printf 'TLS key share artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout_bin=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/stdlib" "$tmp/source"
for module in "$stdlib/"*; do
	if [[ $(basename "$module") == tls ]]; then cp -R "$module" "$tmp/stdlib/tls"; else ln -s "$module" "$tmp/stdlib/"; fi
done
cp "$root/tests/toolchain/fixtures/tls_keyshare_selection.meh" "$tmp/stdlib/tls/"
cat > "$tmp/source/main.meh" <<'MEH'
@inc tls
fn main()
{
	if !tls.ClientSignatureSchemeRegression() { eprintln("client signature scheme check failed"); exit(1) }
	e = tls.KeyShareSelectionRegressions()
	if e != nil { eprintln(e.str()); exit(1) }
	_, e = tls.TlsServer(nil, nil)
	if e == nil { eprintln("nil TLS server connection accepted"); exit(1) }
	println("TLS key share selection: passed")
}
MEH
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/source" --stdlib "$tmp/stdlib" --static-runtime --static-stdlib --force -o "$tmp/probe" > "$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2; exit 1
	fi
	if ! "$timeout_bin" -k 5 30 "$tmp/probe" > "$tmp/stdout" 2> "$tmp/stderr"; then
		cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1
	fi
	printf 'TLS key share selection: passed\n' > "$tmp/expected"
	cmp "$tmp/expected" "$tmp/stdout"
	if [[ -s $tmp/stderr ]]; then cat "$tmp/stderr" >&2; exit 1; fi
	printf 'TLS key share selection: %s passed\n' "${backend:-native}"
done
