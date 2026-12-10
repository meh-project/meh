#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-ir-rewrite.XXXXXX")
cleanup() {
	run_rc=$?
	if (( run_rc == 0 )); then rm -rf "$tmp"; else printf 'IR rewrite test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/ir_identifier_rewrite_unit.meh" "$tmp/unit/"
# Exercise the production lexical helpers without importing the whole compiler.
printf '@mod mehc\n@inc strings\n@inc syntax\n' > "$tmp/unit/rewrite.meh"
awk '
	/^fn llvmIdentifierAt\(/ { copying=1; found++ }
	/^fn llvmDefinitionName\(/ { copying=0 }
	/^fn rewriteLlvmIdentifiers\(/ { copying=1; found++ }
	/^fn internaliseLlvmDefinitions\(/ { copying=0 }
	copying { print }
	END { if (found != 2) exit 1 }
' "$root/mehc/build/driver/ir_anonymise.meh" >> "$tmp/unit/rewrite.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
for backend in '' llvm; do
	name=${backend:-direct}
"$compiler" script --stdlib "${stdlib:-$root/stdlib}" "$root/tests/toolchain/localise_compiler_fixture.meh" "$tmp/unit"
	if ! MEH_BACKEND=$backend MEH_CACHE_DIR="$tmp/cache" "$timeout_bin" -k 5 180 "$compiler" build "$tmp/unit" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		-o "$tmp/$name" --force > "$tmp/$name.build.log" 2>&1; then
		cat "$tmp/$name.build.log" >&2
		exit 1
	fi
	"$timeout_bin" -k 5 20 "$tmp/$name"
done
