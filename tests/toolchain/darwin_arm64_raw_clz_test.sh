#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-raw-clz.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else echo "raw CLZ artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
export MEH_CACHE_DIR="$tmp/cache"
fixture="$root/tests/toolchain/raw_clz.meh"
# Coroutine-capable frames may call the stack-growth guard. Keep rejecting
# every other direct or indirect helper call, including unresolved relocations.
assert_inline_calls() {
	ruby - "$1" "$2" <<'RUBY'
lines = File.readlines(ARGV.fetch(0))
lines.each_with_index do |line, index|
	next unless line.match?(/\b(?:bl|blr)\s/)
	guard = line.match?(/\bbl\s/) &&
		lines.fetch(index + 1, '').strip.match?(/ARM64_RELOC_BRANCH26\s+_meh_morestack\z/)
	abort "raw CLZ: #{ARGV.fetch(1)} retained a helper call: #{line.strip}" unless guard
end
RUBY
}
assert_retained_call() {
	local assembly=$1 target=$2
	if ! rg -q "(bl|b)[[:space:]]+.*<_$target>|ARM64_RELOC_BRANCH26[[:space:]]+_$target([[:space:]]|$)" "$assembly"; then
		echo "raw CLZ: expected a call to _$target in $assembly" >&2; exit 1
	fi
}
for mode in stack locals neon llvm; do
	backend=''; pipeline=$mode
	if [[ $mode == llvm ]]; then backend=llvm; pipeline=neon; fi
	if ! MEH_BACKEND=$backend MEH_ARM64_PIPELINE=$pipeline "$timeout_bin" -k 5 180 "$compiler" build "$fixture" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -Obalanced --force -o "$tmp/$mode" \
		> "$tmp/$mode.build.log" 2>&1; then
		cat "$tmp/$mode.build.log" >&2; exit 1
	fi
	if ! "$timeout_bin" -k 5 30 "$tmp/$mode" > "$tmp/$mode.stdout" 2> "$tmp/$mode.stderr"; then
		cat "$tmp/$mode.stdout" "$tmp/$mode.stderr" >&2; exit 1
	fi
	printf 'leading zero lanes ok\n' | cmp - "$tmp/$mode.stdout"
	[[ ! -s $tmp/$mode.stderr ]]
done
perl -pe 's/^fn main\(\)/fn runValues()/' "$fixture" > "$tmp/coroutine.meh"
cat >> "$tmp/coroutine.meh" <<'MEH'
fn ClzWorker(done:chan[int64]) { runValues(); done <- 1 }
fn main()
{
	done = new(chan[int64], 1)
	task = co ClzWorker(done)
	value = <-done
	wait(task)
	close(done); free(done)
	if value != 1 { exit(70) }
}
MEH
for backend in neon llvm; do
	selector=''; if [[ $backend == llvm ]]; then selector=llvm; fi
	if ! MEH_BACKEND=$selector MEH_ARM64_PIPELINE=neon "$timeout_bin" -k 5 180 "$compiler" build "$tmp/coroutine.meh" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -Obalanced --force -o "$tmp/coroutine-$backend" \
		> "$tmp/coroutine-$backend.build.log" 2>&1; then
		cat "$tmp/coroutine-$backend.build.log" >&2; exit 1
	fi
	for workers in 1 4; do
		for arena in 0 1; do
			label="$tmp/coroutine-$backend-$workers-$arena"
			if ! MEHPROCS=$workers MEH_ARENA=$arena MEH_ARENA_SIZE=1280 MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/coroutine-$backend" > "$label.stdout" 2> "$label.stderr"; then
				cat "$label.stdout" "$label.stderr" >&2; exit 1
			fi
			printf 'leading zero lanes ok\n' | cmp - "$label.stdout"
			printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$label.stderr"
		done
	done
done
if ! MEH_BACKEND_OBJECT_ONLY=1 MEH_ARM64_PIPELINE=neon "$timeout_bin" -k 5 180 "$compiler" build "$fixture" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -Obalanced --force -o "$tmp/lanes.o" \
	> "$tmp/object.build.log" 2>&1; then
	cat "$tmp/object.build.log" >&2; exit 1
fi
for width in 8 16 32 64; do
	"$objdump" -dr --disassemble-symbols="_clz$width" "$tmp/lanes.o" > "$tmp/clz$width.s"
	rg -q "<_clz$width>:" "$tmp/clz$width.s"
	register=w0; if [[ $width == 64 ]]; then register=x0; fi
	rg -q "[[:space:]]clz[[:space:]]+$register, $register" "$tmp/clz$width.s"
	assert_inline_calls "$tmp/clz$width.s" "clz$width"
	for mode in arity type; do
		argument='uint64(1), uint64(2)'
		expected="rawClz$width() accepts 1 uint64 argument(s)"
		if [[ $mode == type ]]; then argument=1; expected="rawClz$width() requires uint64 arguments"; fi
		printf '@unsafe\nfn main() { _ = rawClz%s(%s) }\n' "$width" "$argument" > "$tmp/reject.meh"
		if "$timeout_bin" -k 5 60 "$compiler" check "$tmp/reject.meh" --stdlib "$stdlib" > "$tmp/reject.log" 2>&1; then
			echo "raw CLZ: accepted $width $mode rejection fixture" >&2; exit 1
		fi
		rg -Fq "$expected" "$tmp/reject.log"
	done
done
for name in leadingPath nestedLeadingPath sideLeadingPath leading32Path; do
	"$objdump" -dr --disassemble-symbols="_$name" "$tmp/lanes.o" > "$tmp/$name.s"
	rg -q "<_$name>:" "$tmp/$name.s"
	if [[ $name == leadingPath || $name == nestedLeadingPath || $name == leading32Path ]]; then
		register=x0; if [[ $name == leading32Path ]]; then register=w0; fi
		rg -q "clz[[:space:]]+$register, $register" "$tmp/$name.s"
		assert_inline_calls "$tmp/$name.s" "$name"
	else
		assert_retained_call "$tmp/$name.s" leading
	fi
done
for mode in debug profile undefined thread; do
	flags=(--sanitize="$mode")
	if [[ $mode == debug ]]; then flags=(--debug-info); fi
	if [[ $mode == profile ]]; then flags=(--profile-symbols); fi
	if ! MEH_BACKEND_OBJECT_ONLY=1 MEH_ARM64_PIPELINE=neon "$timeout_bin" -k 5 180 "$compiler" build "$fixture" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -Obalanced --force -o "$tmp/$mode.o" "${flags[@]}" \
		> "$tmp/$mode.build.log" 2>&1; then
		cat "$tmp/$mode.build.log" >&2; exit 1
	fi
	"$objdump" -dr --disassemble-symbols=_leadingPath "$tmp/$mode.o" > "$tmp/$mode.s"
	rg -q '<_leadingPath>:' "$tmp/$mode.s"
	assert_retained_call "$tmp/$mode.s" leading
done
echo 'raw CLZ: stack/locals/NEON/LLVM lane values, zero/truncation, single evaluation, instructions and rejections passed'
