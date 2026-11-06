#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: bulk_bytes_test.sh COMPILER}
work=$(mktemp -d /tmp/meh-bulk-bytes-test.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else echo "bulk byte artefacts: $work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixture="$root/tests/toolchain/fixtures/bulk_bytes"
timeout=$(command -v gtimeout || command -v timeout)
cp "$root/tests/gzip/guard.c" "$work/guard.c"
ruby - "$fixture" > "$work/main.meh" <<'RUBY'
root = ARGV.fetch(0)
puts File.read("#{root}/clone.meh").sub('fn main()', 'fn checkClones()')
puts File.read("#{root}/memory.meh").sub('fn main()', 'fn checkMemory()')
puts File.read("#{root}/copy.meh").sub('fn main()', 'fn checkCopies()')
puts 'fn main() { checkClones(); checkMemory(); checkCopies() }'
RUBY
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$timeout" -k 5 240 \
		"$compiler" build "$work/main.meh" --stdlib "$root/stdlib" --runtime full \
		--static-runtime --static-stdlib --force -o "$work/$backend" > "$work/$backend.build.log" 2>&1; then
		cat "$work/$backend.build.log" >&2; exit 1
	fi
	if ! MEH_LEAK=1 "$timeout" -k 5 60 "$work/$backend" > "$work/stdout" 2> "$work/stderr"; then
		cat "$work/stdout" "$work/stderr" >&2; exit 1
	fi
	printf '%s\n' 'byte clones: independent values and empty allocations passed' \
		'bulk bytes: guarded bounds, alignments, overlap and clearing passed' \
		'checked byte copy: bounds, overlap and nil slices passed' | cmp - "$work/stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$work/stderr"
	printf 'bulk bytes: %s passed\n' "$backend"
done
"$timeout" -k 5 60 "$compiler" script --stdlib "$root/stdlib" "$fixture/clone.meh" > "$work/script.stdout" 2> "$work/script.stderr"
printf 'byte clones: independent values and empty allocations passed\n' | cmp - "$work/script.stdout"
test ! -s "$work/script.stderr"
"$timeout" -k 5 120 "$compiler" script --stdlib "$root/stdlib" "$fixture/copy.meh" > "$work/copy-script.stdout" 2> "$work/copy-script.stderr"
printf 'checked byte copy: bounds, overlap and nil slices passed\n' | cmp - "$work/copy-script.stdout"
test ! -s "$work/copy-script.stderr"
# Compile the production helpers themselves with the minimal freestanding
# runtime, without loading the hosted runtime or coroutine assembly.
mkdir "$work/freestanding"
ruby - "$root/stdlib/runtime" "$fixture/minimal.meh" > "$work/freestanding/main.meh" <<'RUBY'
root = ARGV.fetch(0)
sources = [root + '/byte_memory.meh']
if File.file?(root + '/byte_move_arm64.meh')
 sources += [root + '/byte_move_portable/move.meh', root + '/byte_move_arm64.meh']
end
sources.each { |path| puts File.read(path).sub("@mod runtime\n", '').gsub(/^fn /, "@unsafe\nfn ") }
unless File.file?(root + '/byte_move_arm64.meh')
 puts '@unsafe'
 puts 'fn bytesMovePortableRaw(destination:uint64, source:uint64, count:int64) { bytesMoveRaw(destination, source, count) }'
end
puts File.read(ARGV.fetch(1))
RUBY
if [ -f "$root/stdlib/runtime/asm/byte_move_arm64.s" ]; then
	mkdir "$work/freestanding/asm"
	cp "$root/stdlib/runtime/asm/byte_move_arm64.s" "$root/stdlib/runtime/asm/byte_move_darwin_arm64.s" "$work/freestanding/asm/"
fi
cp "$fixture/minimal_start.S" "$work/freestanding/minimal_start.S"
if ! MEH_CACHE_DIR="$work/cache" "$timeout" -k 5 240 "$compiler" build "$work/freestanding/main.meh" \
	--stdlib "$root/stdlib" --freestanding -T none/arm64 --runtime minimal \
	--linker-script "$fixture/minimal.ld" --force -o "$work/minimal" > "$work/minimal.build.log" 2>&1; then
	cat "$work/minimal.build.log" >&2; exit 1
fi
if command -v qemu-system-aarch64 >/dev/null 2>&1; then
	"$timeout" -k 5 60 qemu-system-aarch64 -machine virt -cpu cortex-a53 -m 128M \
		-nographic -nodefaults -semihosting-config enable=on,target=native -kernel "$work/minimal.elf"
	printf 'bulk bytes: minimal runtime execution passed\n'
else
	printf 'bulk bytes: minimal runtime build passed (QEMU unavailable)\n'
fi
