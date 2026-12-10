#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: harness_options_defaults_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-harness-defaults.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Harness default artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/harness_options/defaults.meh" "$tmp/unit/main.meh"
cp "$root/mehc/tooling/commands/testcmd_process.meh" "$tmp/unit/process.meh"
# Preserve the real defaults and clone. Opaque plan and linker acquisitions
# use SourceInputs as their unit-only class type; CLI tests exercise the real
# types without importing the complete compiler and linker into this unit.
ruby - "$root/mehc/build/driver/build_spec.meh" "$root/mehc/build/driver/build_mehk_options.meh" "$tmp/unit/options.meh" <<'RUBY'
options = File.read(ARGV[0])[/^class BuildOptions\n\{.*?^\}/m] or abort 'missing BuildOptions'
clone = File.read(ARGV[1])[/^fn cloneBuildOptions\(.*?^\}/m] or abort 'missing cloneBuildOptions'
opaque = %w[
  BuildToolInputs WindowsProviderInputs LinuxHostedRecipe InstallProviderPairs
  DarwinObjectInput DarwinSearchInputs DarwinLinkConfig DarwinDriverPlan
  script.MehkPlan macholink.DarwinInputFiles compiler.DynLib
]
File.write(ARGV[2], "@mod mehc\n" + options.gsub(Regexp.union(opaque), "SourceInputs") + "\n" + clone + "\n")
RUBY
sed 's/^@mod compiler$/@mod mehc/' "$root/mehc/compiler/source_inputs.meh" > "$tmp/unit/source_inputs.meh"
sed -n '/^fn checkoutBuildOptions(/,/^}/p' "$root/mehc/build/driver/build_mehk.meh" | sed -e 's/isCompilerProject/checkoutProject/g' -e 's/usesDirectDarwinLink/checkoutDirect/g' -e 's/os.Isdir/checkoutIsdir/g' -e 's/canonicalPath/checkoutCanonical/g' >> "$tmp/unit/options.meh"
{ printf '@mod mehc\n'; sed -n '/^const buildCache/p; /^class BuildCacheRecord$/,/^}/p' "$root/mehc/build/cache/build_cache_record.meh"; } > "$tmp/unit/cache_record.meh"
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then linker="--linker=$MEH_TEST_LLVM_LINKER"; fi; fi
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 grep -Fxq 'ok harness option defaults (39 checks)' "$tmp/run.log"
 [ "$(grep -Fxc DEFAULT_RUN "$tmp/run.log")" = 1 ]
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 rm "$tmp/test"
 printf 'Harness defaults: %s passed (39 real init/clone/checkout/execution checks, zero leaks)\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
