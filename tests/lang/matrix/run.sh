#!/bin/sh
set -eu

# Receiver-form and built-in matrix. Every built-in operation is exercised
# through every receiver expression form the language supports, so a static
# type probe that fails to resolve a form cannot silently drop the call.
#
# The self-hosted compiler runs each fixture through `mehc test`. The seed only
# type-checks the subset it understands; stage 1 lacks the free set()
# constructor, channel methods and os.Progname.
#
# Fixtures can be run piecemeal by name, or as a group:
#
#   tests/lang/matrix/run.sh build
#   tests/lang/matrix/run.sh list map set
#   tests/lang/matrix/run.sh all        # the default
#
# The self-hosted compiler is cached at build/mehc-lang and shared with the
# language suite. Set MEH_MATRIX_SELF to override or MEH_LANG_REBUILD=1 to
# force a rebuild.

root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
self=${MEH_MATRIX_SELF:-${MEH_LANG_SELF:-$root/build/mehc-lang}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-matrix.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "builtin_matrix: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
. "$root/scripts/bootstrap-lib.sh"
seed_args=$(meh_compiler_build_args "$seed")

fixtures="list map set string chan sync buffer scalar iface struct free qualified"
# The seed cannot parse the free set() constructor, channel methods or
# os.Progname, so those fixtures are self-hosted only.
seed_subset="list map string sync buffer scalar iface struct"

build_self()
{
	echo "building self-hosted compiler -> $self"
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build $seed_args "$root/mehc" \
			--stdlib "$root/stdlib" -o "$self" --force >/dev/null \
		|| fail "could not build self-hosted compiler"
}

ensure_self()
{
	if [ "${MEH_LANG_REBUILD:-0}" = "1" ] || [ ! -x "$self" ]; then
		build_self
	fi
}

run_fixture()
{
	name=$1
	case " $fixtures " in
	*" $name "*) ;;
	*) fail "unknown fixture '$name'" ;;
	esac
	# Each fixture is compiled and run on its own: the fixtures deliberately
	# reuse type names (Holder, Box, Source) and would collide in one merged
	# harness.
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_CACHE_DIR="$tmp/self-$name-cache" "$self" test --static-runtime --static-stdlib --timeout 120 \
			--stdlib "$root/stdlib" "$root/tests/lang/matrix/$name.meh" \
			>"$tmp/self-$name.log" 2>&1; then
		cat "$tmp/self-$name.log" >&2
		fail "self-hosted matrix failed for $name"
	fi
	case " $seed_subset " in
	*" $name "*)
		if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/seed-$name-cache" "$seed" check \
				--stdlib "$root/stdlib" "$root/tests/lang/matrix/$name.meh" \
				>"$tmp/seed-$name.log" 2>&1; then
			cat "$tmp/seed-$name.log" >&2
			fail "seed check failed for $name"
		fi
		;;
	esac
}

run_all_parallel()
{
	ensure_self
	pids=""
	for name in $fixtures; do
		sh "$0" "$name" &
		pids="$pids $!"
	done
	rc=0
	for p in $pids; do
		wait "$p" || rc=1
	done
	[ "$rc" -eq 0 ] || fail "one or more fixtures failed"
}

if [ "$#" -eq 0 ]; then
	set -- all
fi

for arg in "$@"; do
	case "$arg" in
	build) build_self ;;
	parallel) run_all_parallel ;;
	all) ensure_self; for name in $fixtures; do run_fixture "$name"; done ;;
	*) ensure_self; run_fixture "$arg" ;;
	esac
done

echo "builtin matrix ok"
