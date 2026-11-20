#!/bin/sh
set -eu
compiler=${1:?usage: arm64_native_program_test.sh COMPILER STDLIB RUNTIME}
stdlib=${2:?usage: arm64_native_program_test.sh COMPILER STDLIB RUNTIME}
runtime=${3:?usage: arm64_native_program_test.sh COMPILER STDLIB RUNTIME}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$runtime" in /*) ;; *) runtime="$PWD/$runtime" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-native-program.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Native program artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1; fi
}
mkdir "$tmp/unit" "$tmp/unit/compiler"
cp "$root/mehc/arm64_native_program.meh" "$root/mehc/arm64_native_startup.meh" "$root/mehc/arm64_constants.meh" "$root/mehc/arm64_data.meh" "$root/mehc/arm64_instruction_output.meh" "$root/tests/toolchain/fixtures/arm64_native_program/unit.meh" "$tmp/unit/"
printf '@mod mehc\n@inc compiler\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/identity.meh"
sed -n '/^fn arm64LibraryIdentityConstant(/,/^}/p; /^fn arm64LibraryIdentityInstructions(/,/^}/p; /^fn arm64LibraryIdentityComparison(/,/^}/p' "$root/mehc/arm64_library_identity.meh" >> "$tmp/unit/identity.meh"
printf '@mod mehc\n@inc compiler\n' > "$tmp/unit/startup_needs_runtime.meh"
sed -n '/^fn arm64RuntimeSymbols(/,/^}/p; /^fn arm64AssemblyNeedsRuntime(/,/^}/p' "$root/mehc/arm64_startup.meh" >> "$tmp/unit/startup_needs_runtime.meh"
cp "$root/tests/toolchain/fixtures/arm64_native_program/startup_reference.meh" "$tmp/unit/"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
cat > "$tmp/unit/compiler/types.meh" <<'MEH'
@mod compiler
enum TK { Int UInt }
class SType { kind:int64; width:int64; name:string; fn init(kind:int64, width:int64, name:string) { self.kind = kind; self.width = width; self.name = name } }
class FnSig { params:[]SType; results:[]SType; module:string; isExtern:bool; abiSymbol:string; fn init() { self.params = new([]SType); self.results = new([]SType) } }
MEH
sed -n '/^const MehSharedABIVersion/p; /^const MehRuntimeABIVersion/p' "$root/mehc/compiler/abi.meh" >> "$tmp/unit/compiler/types.meh"
printf '@mod mehc\n@inc compiler\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/helpers.meh"
sed -n "/^fn arm64Label(/,/^}/p" "$root/mehc/arm64_backend_object.meh" >> "$tmp/unit/helpers.meh"
sed -n "/^fn arm64IntegerType(/,/^}/p" "$root/mehc/arm64_backend_layout.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn arm64ObjectImportsRuntime(/,/^}/p' "$root/mehc/arm64_library_policy.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn arm64GlobalAddressInstructions/,$p' "$root/mehc/arm64_shared_imports.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn arm64FrameWord(/,/^}/p' "$root/mehc/arm64_frame_instructions.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn arm64StackImmediate(/,/^}/p' "$root/mehc/arm64_stack_instructions.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn compilerAbiValue/p; /^fn stdlibAbiValue/p' "$root/mehc/stdlib_version.meh" >> "$tmp/unit/helpers.meh"
sed -n '/^fn runtimeDiagnosticsPolicy(/,/^}/p' "$root/mehc/runtime_diagnostics.meh" >> "$tmp/unit/helpers.meh"
for source in "$tmp/unit/"*.meh; do sed -i '' 's|^@inc compiler$|@inc ./compiler|' "$source"; done
timeout=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
run /usr/bin/clang -c "$root/tests/toolchain/fixtures/arm64_native_program/arguments.c" -o "$tmp/arguments.o"
printf 'fn main() {}\n' > "$tmp/provider.meh"
for flavour in full leak; do
	set -- --runtime full
	if [ "$flavour" = leak ]; then set -- --runtime auto --leakcheck; fi
	run env MEH_BACKEND= MEH_CACHE_DIR="$tmp/provider-cache" LIBRARY_PATH="$(dirname "$runtime")" "$timeout" -k 5 180 "$compiler" run "$tmp/provider.meh" \
		--stdlib "$stdlib" --shared-runtime external --static-stdlib --linker mld --force -o "$tmp/$flavour-provider-probe" "$@"
done
full_runtime=$(find "$tmp/provider-cache" -type f -name libmeh_runtime_full.dylib)
leak_runtime=$(find "$tmp/provider-cache" -type f -name libmeh_runtime_leak.dylib)
test -f "$full_runtime" && test -f "$leak_runtime"
sed -n '/^const Arm64CodeFeatures:/p' "$root/mehc/arm64_code.meh" >> "$tmp/unit/arm64_instruction_output.meh"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for mode in auto full leak; do
		selected_runtime=$runtime
		if [ "$mode" = full ]; then selected_runtime=$full_runtime; fi
		if [ "$mode" = leak ]; then selected_runtime=$leak_runtime; fi
		for void in 0 1; do
			startup_mode=$mode; leak=0; if [ "$mode" = leak ]; then startup_mode=auto; leak=1; fi
			export MEH_NATIVE_PROGRAM_OUTPUT="$tmp/generated" MEH_NATIVE_MODE="$startup_mode" MEH_NATIVE_LEAK="$leak" MEH_NATIVE_VOID="$void"
			"$timeout" -k 5 30 "$tmp/test"
			for source in generated generated.reference; do
				run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
				run "$mc" -triple=aarch64-apple-macos11 -mattr=+crc -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
				for control in apple llvm; do MEH_NATIVE_PROGRAM_CONTROL="$tmp/$control.o" "$timeout" -k 5 30 "$tmp/test"; done
			done
			for object in generated apple llvm; do
				run /usr/bin/clang "$tmp/$object.o" "$tmp/arguments.o" "$selected_runtime" -Wl,-rpath,"$(dirname "$selected_runtime")" -o "$tmp/program"
				if MEH_NATIVE_STARTUP_CHECK=present MEH_LEAK=1 "$timeout" -k 5 15 "$tmp/program" argument > "$tmp/stdout" 2> "$tmp/stderr"; then status=0; else status=$?; fi
				expected=7; if [ "$void" = 1 ]; then expected=0; fi
				if [ "$status" != "$expected" ]; then cat "$tmp/stdout" "$tmp/stderr" >&2; printf 'native startup status %s, expected %s\n' "$status" "$expected" >&2; exit 1; fi
				test ! -s "$tmp/stdout"
				if [ "$mode" = auto ]; then test ! -s "$tmp/stderr"; else printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected"; cmp "$tmp/expected" "$tmp/stderr"; fi
			done
		done
	done
done
printf 'Native ARM64 program/startup: typed objects match legacy startup and both assemblers; arguments/environment/status/leaks pass\n'
