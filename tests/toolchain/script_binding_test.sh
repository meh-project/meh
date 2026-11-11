#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: script_binding_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-constant-binding.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" -eq 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "constant binding artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'dependencies root root imported other imported\nshadow local\njoined other!\n' > "$tmp/expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leaks"
printf 'scopes function function captured caller\n' > "$tmp/scopes"
printf 'floats true true true true true true true true\n' > "$tmp/floats"
printf 'float globals ok\n' > "$tmp/float-globals"
printf 'branch bindings ok\n' > "$tmp/branches"
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	for fixture in modules scalar scopes numeric floats float-globals branches; do
		source="$root/tests/script/constant_bindings/main.meh"
		if [ "$fixture" = scalar ]; then source="$root/tests/toolchain/fixtures/darwin_arm64_typed_constant_shadow/main.meh"; fi
		if [ "$fixture" = scopes ]; then source="$root/tests/script/function_bindings.meh"; fi
		if [ "$fixture" = numeric ]; then source="$root/tests/script/numeric_parsing.meh"; fi
		if [ "$fixture" = floats ]; then source="$root/tests/script/float_literals.meh"; fi
		if [ "$fixture" = float-globals ]; then source="$root/tests/toolchain/fixtures/float_globals/main.meh"; fi
		if [ "$fixture" = branches ]; then source="$root/tests/script/branch_bindings.meh"; fi
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache-$backend" "$compiler" build "$source" \
			--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib $linker --force \
			-o "$tmp/$backend-$fixture" > "$tmp/$backend-$fixture.build.log" 2>&1 || {
			cat "$tmp/$backend-$fixture.build.log" >&2; exit 1
		}
		MEH_LEAK=1 "$tmp/$backend-$fixture" > "$tmp/$backend-$fixture.out" 2> "$tmp/$backend-$fixture.err"
		cmp "$tmp/leaks" "$tmp/$backend-$fixture.err"
		case "$fixture" in
			modules) cmp "$tmp/expected" "$tmp/$backend-$fixture.out" ;;
			scopes) cmp "$tmp/scopes" "$tmp/$backend-$fixture.out" ;;
			numeric) cmp "$root/tests/script/numeric_parsing.expected" "$tmp/$backend-$fixture.out" ;;
			floats|float-globals|branches) cmp "$tmp/$fixture" "$tmp/$backend-$fixture.out" ;;
			scalar) [ ! -s "$tmp/$backend-$fixture.out" ] ;;
		esac
	done
	rm -rf "$tmp/cache-$backend"
done
echo 'script binding: native/LLVM constant, function and branch scopes pass with zero leaks'
