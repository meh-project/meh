#!/bin/sh
set -eu
compiler=${1:?usage: callable_binding_test.sh COMPILER STDLIB [CACHE] [all|check|native|llvm]}
stdlib=${2:?usage: callable_binding_test.sh COMPILER STDLIB [CACHE] [all|check|native|llvm]}
mode=${4:-all}
case "$mode" in
	all) backends='native llvm' ;;
	check) backends= ;;
	native|llvm) backends=$mode ;;
	*) echo 'callable binding: invalid mode' >&2; exit 2 ;;
esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-callable-binding.XXXXXX")
cache=${3:-"$tmp/cache"}
cleanup() { rc=$?; if [ "$rc" -eq 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "callable binding artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/projects"
for source in "$root/tests/toolchain/fixtures/callable_binding/"*.meh; do
	name=$(basename "$source" .meh)
	mkdir "$tmp/projects/$name"
	cp "$source" "$tmp/projects/$name/main.meh"
done
cp -R "$root/tests/toolchain/fixtures/callable_binding/generic_module" "$tmp/projects/generic_module"
find "$tmp/projects" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
if [ "$mode" != llvm ]; then
	for name in intrinsic source_override module_intrinsic qualified_import measured co_calls generic_module; do
		if ! "$timeout" -k 2 30 "$compiler" check "$tmp/projects/$name/main.meh" --stdlib "$stdlib" > "$tmp/$name.check.log" 2>&1; then
			cat "$tmp/$name.check.log" >&2; exit 1
		fi
	done
	while read -r name diagnostic; do
		rc=0
		"$timeout" -k 2 30 "$compiler" check "$tmp/projects/$name/main.meh" --stdlib "$stdlib" > "$tmp/$name.check.log" 2>&1 || rc=$?
		if [ "$rc" -ne 1 ] || ! grep -Fq "$diagnostic" "$tmp/$name.check.log"; then
			cat "$tmp/$name.check.log" >&2; echo "callable binding: expected $name diagnostic" >&2; exit 1
		fi
	done <<'CASES'
missing_import unknown function 'os.SetLen'
bare_import use 'os.SetLen'
generic_main 'fn main' must not have type parameters
co_bare co requires a function call
co_grouped_bare co requires a function call
co_scalar co requires a function call
co_string co requires a function call
co_constructor co requires a function call
co_arity expects 1 arguments, got 0
CASES
fi
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
failed=0
for backend in $backends; do
	case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) if [ "$backend" = native ]; then continue; fi ;; esac
	selection=; set -- --linker mld
	if [ "$backend" = llvm ]; then
		selection=llvm; set --
		if [ -n "${MEH_CALLABLE_LLVM_LINKER:-}" ]; then set -- --linker "$MEH_CALLABLE_LLVM_LINKER"; fi
	fi
	for name in ${MEH_CALLABLE_PROJECTS:-intrinsic source_override co_calls}; do
		if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" build "$tmp/projects/$name/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib "$@" --force -o "$tmp/program" \
			> "$tmp/$backend-$name.build.log" 2>&1; then cat "$tmp/$backend-$name.build.log" >&2; exit 1; fi
		cases=basic
		if [ "$name" = intrinsic ]; then cases='basic fresh field global manual nil-str str-field cancel-setlen cancel-str measured regex'; fi
		for test in $cases; do
			rc=0
			MEH_INTRINSIC_CASE="$test" MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/program" > "$tmp/$backend-$name-$test.stdout" 2> "$tmp/$backend-$name-$test.stderr" || rc=$?
			if [ "$rc" -ne 0 ] || [ -s "$tmp/$backend-$name-$test.stdout" ] || ! cmp -s "$tmp/expected.stderr" "$tmp/$backend-$name-$test.stderr"; then
				printf 'callable binding: %s/%s/%s failed (status %s)\n' "$backend" "$name" "$test" "$rc" >&2
				cat "$tmp/$backend-$name-$test.stdout" "$tmp/$backend-$name-$test.stderr" >&2
				failed=1
			fi
		done
		rm "$tmp/program"
	done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
[ "$failed" -eq 0 ]
printf 'Callable binding: %s checks passed\n' "$mode"
