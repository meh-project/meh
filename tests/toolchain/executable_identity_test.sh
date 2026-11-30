#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler path required}
stdlib=${2:-"$root/stdlib"}
source_root=${3:-"$root"}
. "$root/tests/toolchain/compiler_fixture_source.sh"
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
test_tmp=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$test_tmp"
tmp=$(mktemp -d "$test_tmp/codex-meh-executable-identity.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Executable identity artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf '@inc os\n' > "$tmp/main.meh"
sed '/^@mod /d' "$(compiler_fixture_source "$source_root" build/cache/build_hash.meh)" >> "$tmp/main.meh"
if [ -f "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" ]; then sed '/^@mod /d; /^@inc crypto$/d' "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" >> "$tmp/main.meh"; fi
awk '/^fn executableContentHash\(/{copy=1} copy{print} copy && /^}$/{exit}' "$(compiler_fixture_source "$source_root" tooling/toolchain/native_tools.meh)" >> "$tmp/main.meh"
cat >> "$tmp/main.meh" <<'MEH'
fn referenceHash(seed:int64, data:[]byte) int64
{
	for value = data { seed = (seed * 33 + int(value)) & 0xffffffff }
	ret seed
}
fn main() int64
{
	empty:string = nil
	if hashStrAppend(5381, empty) != 5381 { println("empty hash changed"); ret 1 }
	for size = [0, 1, 2, 3, 4, 5, 7, 8, 9, 63, 64, 65, 4095, 4096, 4097]
	{
		data = bytes(size)
		for i = 0; i < size; i += 1 { data[i] = byte((i * 73 + 19) % 256) }
		text = str(data, 0, size)
		for seed = [0, 5381, 2147483647, 4294967295]
		{
			if hashStrAppend(seed, text) != referenceHash(seed, data)
			{
				println("bytewise hash differs at size {} and seed {}", size, seed); ret 1
			}
		}
	}
	path, _ = os.Getenv("MEH_HASH_TEST_PATH")
	for size = [0, 1, 2, 65535, 65536, 65537, 67108865]
	{
		input = path + "-" + size.str()
		actual, hashError = executableContentHash(input)
		if hashError != nil { println(hashError.str()); ret 1 }
		expected, readError = os.Readfile(input + ".expected")
		if readError != nil or actual != expected { println("streamed identity differs at size {}", size); ret 1 }
		again, hashError = executableContentHash(input)
		if hashError != nil or actual != again { println("unchanged identity differs"); ret 1 }
	}
	if os.Writefile(path, "Aa") != nil { ret 1 }
	first, firstError = executableContentHash(path)
	if os.Writefile(path, "B@") != nil { ret 1 }
	second, secondError = executableContentHash(path)
	if firstError != nil or secondError != nil or first == second { println("equal-length tool collision"); ret 1 }
	_, missingError = executableContentHash(path + ".missing")
	if missingError == nil { println("missing executable was accepted"); ret 1 }
	ret 0
}
MEH
ruby - "$tmp/binary" <<'RUBY_REF'
require 'digest'
[0, 1, 2, 65535, 65536, 65537, 67108865].each do |size|
	path = "#{ARGV[0]}-#{size}"
	# Sparse data covers Readfile's limit without retaining a large test file.
	File.open(path, 'wb') do |f|
		f.truncate(size)
		if size > 0 then f.seek(size - 1); f.write("\xff".b) end
	end
	sha = Digest::SHA256
	state = sha.digest('meh-tool-content-v2') + sha.digest(size.to_s)
	File.open(path, 'rb') do |f|
		while chunk = f.read(65536)
			state = sha.digest(state) + sha.digest(chunk)
		end
	end
	File.write(path + '.expected', sha.hexdigest(state))
end
RUBY_REF
mkdir "$tmp/io" "$tmp/io-data"
cp "$root/tests/toolchain/fixtures/executable_identity_io/main.meh" "$tmp/io/main.meh"
cp "$(compiler_fixture_source "$source_root" build/cache/build_hash.meh)" "$tmp/io/build_hash.meh"
if [ -f "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" ]; then cp "$(compiler_fixture_source "$source_root" platform/host/build_digest_linux.meh)" "$tmp/io/digest.meh"; fi
{ printf '@mod mehc\n'; awk '/^fn executableContentHash\(/{copy=1} copy{print} copy && /^}$/{exit}' "$(compiler_fixture_source "$source_root" tooling/toolchain/native_tools.meh)"; } | sed 's/os.Open(/Open(/' > "$tmp/io/hash.meh"
find "$tmp/io" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$tmp/main.meh" "$compiler" >> "$tmp/frozen.sha256"
shasum -a 256 "$tmp"/binary-* >> "$tmp/frozen.sha256"
for backend in ${MEH_TEST_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --strip never $linker -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 MEH_HASH_TEST_PATH="$tmp/binary" "$tmp/check" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
	rm "$tmp/check"
if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$tmp/io" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --strip never $linker -o "$tmp/check-io" > "$tmp/build-io.log" 2>&1; then cat "$tmp/build-io.log" >&2; exit 1; fi
if ! MEH_LEAK=1 "$tmp/check-io" "$tmp/io-data" > "$tmp/run-io.log" 2>&1; then cat "$tmp/run-io.log" >&2; exit 1; fi
grep -Fxq 'ok tool identity I/O (57 checks)' "$tmp/run-io.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run-io.log"
rm "$tmp/check-io"
	printf 'executable identity: %s independent vectors, chunk boundaries, >64 MiB and collision controls pass\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
