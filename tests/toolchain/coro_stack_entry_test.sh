#!/bin/sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
seed="${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}"
compiler="${1:-}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-coro-stack-entry.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "coro_stack_entry_test: $*" >&2
	exit 1
}

if [ -z "$compiler" ]; then
	[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
	if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
		--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/stage2-build.log" 2>&1
	then
		cat "$tmp/stage2-build.log" >&2
		fail "could not build stage2"
	fi
	compiler="$tmp/stage2"
fi

[ -x "$compiler" ] || fail "self-hosted compiler not found: $compiler"

emit_ir()
{
	target=$1
	output=$2
	tag=$(printf '%s' "$target" | tr / -)
	MEH_CACHE_DIR="$tmp/cache-$tag" "$compiler" emit-ir \
		"$root/tests/toolchain/fixtures/module_coro/main.meh" --stdlib "$root/stdlib" -T "$target" --profile-symbols \
		-o "$output" --force >"$tmp/emit-$tag.log" 2>&1 \
		|| { cat "$tmp/emit-$tag.log" >&2; fail "could not emit $target IR"; }
}

extract_body()
{
	symbol=$1
	source_file=$2
	destination_file=$3
	awk -v symbol="$symbol" '
		BEGIN { found = 0; closed = 0 }
		!found && /^define / && index($0, symbol) { found = 1 }
		found {
			print
			if ($0 ~ /^}$/) { closed = 1; exit }
		}
		END {
			if (!found || !closed) exit 1
		}
	' "$source_file" >"$destination_file" || fail "could not extract $symbol from $source_file"
}

for target in macos/arm64 linux/x86_64
do
	tag=$(printf '%s' "$target" | tr / -)
	output="$tmp/$tag.ll"
	emit_ir "$target" "$output"

	extract_body '@mehfn.coroStart(' "$output" "$tmp/coroStart-$tag.ll"
	if grep -Eq 'meh_stack_limit|meh_morestack' "$tmp/coroStart-$tag.ll"; then
		fail "$target coroStart contains a stack check"
	fi

	for helper in coroRootsRelocate coroStackCopyArena coroStackCopyArenaNative coroStackMigrate coroStackMigrateNative coroMorestack coroStackGrowthSignal
	do
		extract_body "@mehfn.$helper(" "$output" "$tmp/$helper-$tag.ll"
		if grep -q 'call void @meh_morestack(' "$tmp/$helper-$tag.ll"; then
			fail "$target $helper contains a recursive meh_morestack call"
		fi
	done

	extract_body '@mehfn.modulecoro.worker(' "$output" "$tmp/worker-$tag.ll"
	case "$target" in
		linux/x86_64)
			grep -q 'call i64 @meh_stack_limit()' "$tmp/worker-$tag.ll" \
				|| fail "$target modulecoro.worker is missing its TLS stack-limit load"
			if grep -q 'llvm\.read_register\.i64' "$tmp/worker-$tag.ll"; then
				fail "$target modulecoro.worker still reads a stack-limit register"
			fi
			;;
		*)
			if grep -q 'meh_stack_limit' "$tmp/worker-$tag.ll"; then
				fail "$target modulecoro.worker still calls the out-of-line stack-limit helper"
			fi
			grep -Eq 'call i64 @llvm\.read_register\.i64\(metadata ![0-9]+\)' "$tmp/worker-$tag.ll" \
				|| fail "$target modulecoro.worker is missing its inline stack-limit load"
			;;
	esac
	case "$target" in
		macos/arm64)
			grep -q 'target-features.*+reserve-x28' "$output" \
				|| fail "$target is missing the reserved x28 target feature"
			grep -q '!.* = !{!"x28"}' "$output" \
				|| fail "$target is missing x28 register metadata"
			;;
		linux/x86_64)
			if grep -q 'target-features.*+reserve-r15' "$output"; then
				fail "$target uses the unsupported reserve-r15 target feature"
			fi
			if grep -q '!.* = !{!"r15"}' "$output"; then
				fail "$target emits obsolete r15 register metadata"
			fi
			;;
	esac
	grep -q 'meh_morestack' "$tmp/worker-$tag.ll" \
		|| fail "$target modulecoro.worker is missing its growth call"

	extract_body '@co_wrapper' "$output" "$tmp/wrapper-$tag.ll"
	grep -q 'call void @mehfn.modulecoro.worker' "$tmp/wrapper-$tag.ll" \
		|| fail "$target co_wrapper does not call modulecoro.worker"
done

# Linux/x86-64 must not reserve r15: it is an ordinary callee-saved register.
cp "$root/tests/toolchain/fixtures/module_coro/main.meh" "$tmp/reservation.meh"
MEH_CACHE_DIR="$tmp/reservation-cache" "$compiler" build \
	"$tmp/reservation.meh" --stdlib "$root/stdlib" -T linux/x86_64 -o "$tmp/reservation" --force -v \
	>"$tmp/reservation.log" 2>&1 || true
if grep -F -- '--reserve-regs-for-regalloc=r15' "$tmp/reservation.log"; then
	fail "linux/x86_64 llc command reserves r15"
fi
if grep -F '+reserve-r15' "$tmp/reservation.log"; then
	fail "linux/x86_64 build uses the unsupported reserve-r15 target feature"
fi

echo "coro stack entry: ok"
