#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: stream_boundaries_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-gzip-boundaries.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Gzip boundary artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/stdlib"
for module in "$root/stdlib"/*; do
	name=${module##*/}
	case "$name" in compress) cp -R "$module" "$tmp/stdlib/$name" ;; *) ln -s "$module" "$tmp/stdlib/$name" ;; esac
done
# Expose existing private limit helpers only in this isolated test overlay.
cat > "$tmp/stdlib/compress/deflate/boundary_probe.meh" <<'MEH'
@mod deflate
fn AuditGunzipLimit(data:[]byte, limit:int64) []byte, error
{
	out, err = dfdeflateGunzipLimit(data, limit)
	ret out, err
}
fn AuditReadBytes(source:io.Reader, limit:int64) []byte, error
{
	reader = new BitReader(bytes(0), 0)
	reader.initStream(source, limit)
	out = new([]byte)
	for reader.hasByte() { value, _ = reader.byte(); append(out, byte(value)) }
	ret out, reader.err
}
fn AuditReaderReset(failed:io.Reader, source:io.Reader) bool
{
	reader = new BitReader(bytes(0), 0)
	reader.initStream(failed, -1)
	for reader.hasByte() { _, _ = reader.byte() }
	if reader.err == nil { ret false }
	reader.initStream(source, -1)
	ret reader.Bits(8) == 97 and reader.Error() == nil
}
MEH
cat > "$tmp/stdlib/compress/gzip/boundary_probe.meh" <<'MEH'
@mod gzip
fn AuditGunzipLimit(data:[]byte, limit:int64) []byte, error
{
	out, err = gunzipLimit(data, limit)
	ret out, err
}
fn AuditReadBytes(source:io.Reader, limit:int64) []byte, error
{
	reader = new BitReader(bytes(0), 0)
	reader.initStream(source, limit)
	out = new([]byte)
	for reader.hasByte() { value, _ = reader.byte(); append(out, byte(value)) }
	ret out, reader.err
}
fn AuditReaderReset(failed:io.Reader, source:io.Reader) bool
{
	reader = new BitReader(bytes(0), 0)
	reader.initStream(failed, -1)
	for reader.hasByte() { _, _ = reader.byte() }
	if reader.err == nil { ret false }
	reader.initStream(source, -1)
	ret reader.Bits(8) == 97 and reader.Error() == nil
}
MEH
go run "$root/tests/gzip/stream_boundaries_reference.go" "$tmp"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 2 90 "$compiler" build "$root/tests/gzip/stream_boundaries.meh" \
		--stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/check" \
		> "$tmp/$backend-build.log" 2>&1 || { cat "$tmp/$backend-build.log" >&2; exit 1; }
	"$timeout" -k 2 30 "$tmp/check" "$tmp" > "$tmp/$backend.log" 2>&1 || { cat "$tmp/$backend.log" >&2; exit 1; }
	cat "$tmp/$backend.log"
done
