#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bench-lib.sh"
bench_require_root "$root"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coro-scalar-inline.XXXXXX")
cleanup() {
	status=$?
	if ((status == 0)); then rm -rf "$tmp"; else echo "coroutine scalar inline artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
objdump=$(sh "$root/scripts/llvm-tool.sh" llvm-objdump)
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND MEH_BACKEND_OBJECT_ONLY MEH_LEAK MEH_CORO_STATS
export MEH_ARM64_PIPELINE=neon MEH_CACHE_DIR="$tmp/cache"
fixture="$MEH_BENCH_ROOT/darwin-arm64/local_scalar_call_inline.meh"
# Reuse the ordinary inliner's edge cases inside a real coroutine. Preserve
# the existing statement lines for the separate diagnostic fixtures below.
perl -pe 's/^fn main\(\)/fn verifyScalarInline()/; s/scalar inline calls ok/coroutine scalar inline calls ok/' "$fixture" > "$tmp/check.meh"
cat >> "$tmp/check.meh" <<'MEH'
fn VerifyWorker(done:chan[int64]) { done <- verifyScalarInline() }
fn main() int64
{
	done = new(chan[int64], 1)
	task = co VerifyWorker(done)
	result = <-done
	wait(task)
	close(done); free(done)
	ret result
}
MEH
build() {
	local source=$1 output=$2 backend=$3
	shift 3
	if ! MEH_BACKEND=$backend "$timeout_bin" -k 5 180 "$compiler" build "$source" --stdlib "$stdlib" \
		-Obalanced --force -o "$output" "$@" > "$output.build.log" 2>&1; then
		cat "$output.build.log" >&2; exit 1
	fi
}
call_present() {
	local assembly=$1 target=$2
	rg -q "(bl|b)[[:space:]]+.*<_$target>|ARM64_RELOC_BRANCH26[[:space:]]+_$target([[:space:]]|$)" "$assembly"
}
for backend in stack locals neon llvm; do
	selected=''; pipeline=$backend
	if [[ $backend == llvm ]]; then selected=llvm; pipeline=neon; fi
	export MEH_ARM64_PIPELINE=$pipeline
	build "$tmp/check.meh" "$tmp/$backend" "$selected" --runtime full --static-runtime --static-stdlib
	for workers in 1 2 4 10; do
		for arena in 0 1; do
			label="$tmp/$backend-$workers-$arena"
			if ! MEHPROCS=$workers MEH_ARENA=$arena MEH_ARENA_SIZE=1280 MEH_LEAK=1 "$timeout_bin" -k 5 30 "$tmp/$backend" \
				> "$label.stdout" 2> "$label.stderr"; then
				cat "$label.stdout" "$label.stderr" >&2; exit 1
			fi
			printf 'coroutine scalar inline calls ok\n' | cmp - "$label.stdout"
			printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$label.stderr"
		done
	done
done
export MEH_ARM64_PIPELINE=neon
for mode in ordinary debug profile undefined thread; do
	flags=()
	case $mode in
		debug) flags=(--debug-info) ;;
		profile) flags=(--profile-symbols) ;;
		undefined|thread) flags=(--sanitize="$mode") ;;
	esac
	MEH_BACKEND_OBJECT_ONLY=1 build "$tmp/check.meh" "$tmp/$mode.o" '' ${flags[@]+"${flags[@]}"}
	for name in fastPath dynamicPath fallbackPath unsignedPath narrowPath assignmentPath conditionalPath ninePath; do
		assembly="$tmp/$mode-$name.s"
		"$objdump" -dr --disassemble-symbols="_$name" "$tmp/$mode.o" > "$assembly"
		rg -q "<_$name>:" "$assembly"
	done
	if [[ $mode == ordinary ]]; then
		for pair in fastPath:step dynamicPath:step unsignedPath:unsignedStep assignmentPath:assignmentStep conditionalPath:conditionalStep; do
			if call_present "$tmp/$mode-${pair%:*}.s" "${pair#*:}"; then
				echo "coroutine scalar inline: ${pair%:*} retained a ${pair#*:} call" >&2; exit 1
			fi
		done
		rg -q 'ARM64_RELOC_BRANCH26[[:space:]]+_mehfn.divZero' "$tmp/$mode-dynamicPath.s"
		for pair in fallbackPath:step narrowPath:narrowStep ninePath:nineStep; do
			call_present "$tmp/$mode-${pair%:*}.s" "${pair#*:}"
		done
	else
		call_present "$tmp/$mode-fastPath.s" step
	fi
done
for site in callee caller; do
	fixture="$MEH_BENCH_ROOT/darwin-arm64/local_scalar_call_inline_zero.meh"; line=3
	if [[ $site == caller ]]; then fixture="$MEH_BENCH_ROOT/darwin-arm64/local_scalar_call_inline_caller_zero.meh"; line=9; fi
	perl -pe 's/^fn main\(\)/fn runCase()/' "$fixture" > "$tmp/zero-$site.meh"
	cat >> "$tmp/zero-$site.meh" <<'MEH'
fn TrapWorker(done:chan[int64]) { done <- runCase() }
fn main() int64
{
	done = new(chan[int64], 1)
	task = co TrapWorker(done)
	result = <-done
	wait(task)
	ret result
}
MEH
	for backend in native llvm; do
		selected=''; location="$tmp/zero-$site.meh"
		if [[ $backend == llvm ]]; then selected=llvm; location=source; fi
		binary="$tmp/zero-$site-$backend"
		build "$tmp/zero-$site.meh" "$binary" "$selected" --runtime full --static-runtime --static-stdlib
		set +e
		"$timeout_bin" -k 5 30 perl -e 'my $p=shift; system {$p} $p; my $s=$?; exit(($s&127)?128+($s&127):$s>>8)' \
			"$binary" > "$binary.stdout" 2> "$binary.stderr"
		status=$?
		set -e
		if [[ $status != 134 || -s $binary.stdout || $(head -1 "$binary.stderr") != "runtime: integer division by zero at $location:$line" ]]; then
			cat "$binary.stdout" "$binary.stderr" >&2; echo "unexpected $backend $site trap: status $status" >&2; exit 1
		fi
	done
done
echo 'coroutine scalar inline: native/LLVM values, zero leaks, fallback calls and source-labelled traps passed'
