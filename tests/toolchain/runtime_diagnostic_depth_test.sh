#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: runtime_diagnostic_depth_test.sh COMPILER STDLIB}
stdlib=${2:?usage: runtime_diagnostic_depth_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-diagnostic-depth.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Diagnostic depth artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/arm64_runtime_policy_depth.meh" "$tmp/unit/unit.meh"
printf '@mod mehc\n' > "$tmp/unit/actual.meh"
for function in arm64NodeDepth arm64NodeDepthValue; do
	sed -n "/^fn $function(/,/^}/p" "$root/mehc/arm64/lowering/statements/arm64_backend_locals.meh" >> "$tmp/unit/actual.meh"
done
sed -n '/^fn arm64ConstantKey(/,/^}/p' "$root/mehc/arm64/lowering/statements/arm64_backend_symbols.meh" >> "$tmp/unit/actual.meh"
for function in arm64ConstantBool arm64ConstantFalseLoop arm64ConstantNatural arm64ConstantBoolValue; do
	sed -n "/^fn $function(/,/^}/p" "$root/mehc/arm64/lowering/expressions/arm64_constant_branches.meh" >> "$tmp/unit/actual.meh"
done
for function in arm64StatementKey arm64UseStatementScope; do
	sed -n "/^fn $function(/,/^}/p" "$root/mehc/arm64/lowering/statements/arm64_statement_bindings.meh" >> "$tmp/unit/actual.meh"
done
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for backend in ${MEH_DEPTH_BACKENDS:-native}; do
	selected_compiler=$compiler
	selection=
	if [ "$backend" = llvm ]; then
		selected_compiler=${MEH_TEST_LLVM_COMPILER:?set MEH_TEST_LLVM_COMPILER to the historical compiler}
		selection=llvm
	fi
	set --
	if [ "$backend" = native ]; then set -- --linker mld
	elif [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- --linker "$MEH_TEST_LLVM_LINKER"; fi
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	if ! MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND="$selection" "$timeout" -k 5 120 "$selected_compiler" build "$tmp/unit/unit.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --strip never "$@" --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	for mode in condition arm; do
		if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" "$mode" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
		grep -Fxq 'node depth policy ok' "$tmp/stdout"
		grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/stderr"
	done
	rm "$tmp/test"
	printf 'Runtime diagnostic depth: %s passed\n' "$backend"
done
