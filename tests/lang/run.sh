#!/bin/sh
set -eu

# Language regression suite. The tests are split into named chunks so a slow
# or failing area can be run on its own:
#
#   tests/lang/run.sh build      # build the self-hosted compiler once
#   tests/lang/run.sh core       # build-and-run language fixtures
#   tests/lang/run.sh match
#   tests/lang/run.sh generics
#   tests/lang/run.sh selfhost
#   tests/lang/run.sh http
#   tests/lang/run.sh unused
#   tests/lang/run.sh fields     # field/argument evaluation and cancellation
#   tests/lang/run.sh llvm-fields # explicit LLVM backend and tools
#   tests/lang/run.sh ownership  # native ARM64 completion and cancellation
#   tests/lang/run.sh all        # everything (the default)
#
# The self-hosted compiler is cached at build/mehc-lang and reused across
# chunk invocations. Set MEH_LANG_SELF to override the path or
# MEH_LANG_REBUILD=1 to force a rebuild.

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}
self=${MEH_LANG_SELF:-$root/build/mehc-lang}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-lang.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "lang_regressions: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"
. "$root/scripts/bootstrap-lib.sh"
seed_args=$(meh_compiler_build_args "$seed")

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

# Share providers within this invocation, keeping compiler and backend identities
# separate. Programme builds remain forced; isolated acceptance scripts keep
# their own caches.
build_and_run()
{
	compiler=$1
	name=$2
	fixture=$3
	if [ "$compiler" = "$seed" ]; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="${MEH_LANG_SEED_CACHE:-$tmp/seed-${MEH_BACKEND:-native}-cache}" "$compiler" build $seed_args "$fixture" \
				--stdlib "$root/stdlib" -o "$tmp/$name-seed" >/dev/null
		"$tmp/$name-seed"
		return
	fi
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="${MEH_LANG_SELF_CACHE:-$tmp/self-${MEH_BACKEND:-native}-cache}" "$compiler" build --static-runtime --static-stdlib "$fixture" \
			--stdlib "$root/stdlib" -o "$tmp/$name-self" >/dev/null
	"$tmp/$name-self"
}

run_self_test()
{
	name=$1
	fixture=$2
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="${MEH_LANG_SELF_CACHE:-$tmp/self-${MEH_BACKEND:-native}-cache}" "$self" test --static-runtime --static-stdlib \
			--stdlib "$root/stdlib" "$fixture" >"$tmp/$name.log" 2>&1; then
		cat "$tmp/$name.log" >&2
		fail "self-hosted $name tests failed"
	fi
}

chunk_core()
{
	if env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_CACHE_DIR="$tmp/manual-nested-tuple-discard-cache" "$self" check \
		--stdlib "$root/stdlib" "$root/tests/lang/manual_nested_tuple_discard.meh" \
		>"$tmp/manual-nested-tuple-discard.log" 2>&1; then
		cat "$tmp/manual-nested-tuple-discard.log" >&2
		fail "accepted a discarded owned nested tuple in a manual function"
	fi
	grep -Fq "$root/tests/lang/manual_nested_tuple_discard.meh:4:1: error: owned tuple value 'value' is discarded in manual function" \
		"$tmp/manual-nested-tuple-discard.log" || {
		cat "$tmp/manual-nested-tuple-discard.log" >&2
		fail "manual nested tuple discard diagnostic was not source-labelled"
	}
	build_and_run "$seed" globals "$root/tests/toolchain/globals.meh"
	build_and_run "$self" globals "$root/tests/toolchain/globals.meh"
	build_and_run "$self" preloaded-runtime-import-cycle "$root/tests/lang/preloaded_runtime_import_cycle.meh"
	build_and_run "$seed" global-iface-dispatch "$root/tests/lang/global_iface_dispatch.meh"
	build_and_run "$self" global-iface-dispatch "$root/tests/lang/global_iface_dispatch.meh"
	build_and_run "$seed" zero-values "$root/tests/lang/zero_values.meh"
	build_and_run "$self" zero-values "$root/tests/lang/zero_values.meh"
	build_and_run "$seed" type-builtin "$root/tests/lang/type_builtin.meh"
	build_and_run "$self" type-builtin "$root/tests/lang/type_builtin.meh"
	build_and_run "$seed" numeric-casts "$root/tests/lang/numeric_casts.meh"
	build_and_run "$self" numeric-casts "$root/tests/lang/numeric_casts.meh"
	build_and_run "$self" runtime-alloc-boundaries "$root/tests/lang/runtime_alloc_boundaries.meh"
	build_and_run "$self" float-field-assign "$root/tests/lang/float_field_assign.meh"
	build_and_run "$seed" any-maps "$root/tests/lang/any_maps.meh"
	build_and_run "$self" any-maps "$root/tests/lang/any_maps.meh"
	build_and_run "$seed" slice-bounds "$root/tests/lang/slice_bounds.meh"
	build_and_run "$self" slice-bounds "$root/tests/lang/slice_bounds.meh"
	build_and_run "$seed" slice-struct-value "$root/tests/lang/slice_struct_value.meh"
	build_and_run "$self" slice-struct-value "$root/tests/lang/slice_struct_value.meh"
	build_and_run "$self" narrow-negative-lists "$root/tests/lang/narrow_negative_lists.meh"
	build_and_run "$self" list-pair-reads "$root/tests/lang/list_pair_reads.meh"
	build_and_run "$self" struct-list-index "$root/tests/lang/struct_list_index.meh"
	build_and_run "$self" nested-struct-copy "$root/tests/lang/nested_struct_copy.meh"
	build_and_run "$self" global-struct-copy "$root/tests/lang/global_struct_copy.meh"
	build_and_run "$self" global-struct-zero "$root/tests/lang/global_struct_zero.meh"
	build_and_run "$self" global-struct-field-updates "$root/tests/lang/global_struct_field_updates.meh"
	build_and_run "$self" global-struct-initialisers "$root/tests/lang/global_struct_initialisers.meh"
	build_and_run "$self" struct-method-parameters "$root/tests/lang/struct_method_parameters.meh"
	build_and_run "$self" struct-borrowed-results "$root/tests/lang/struct_borrowed_results.meh"
	build_and_run "$self" struct-borrowed-tuple-results "$root/tests/lang/struct_borrowed_tuple_results.meh"
	build_and_run "$self" struct-function-values "$root/tests/lang/struct_function_values.meh"
	build_and_run "$self" struct-record-captures "$root/tests/lang/struct_record_captures.meh"
	build_and_run "$self" struct-record-pairs "$root/tests/lang/struct_record_pairs.meh"
	build_and_run "$self" struct-function-parameters "$root/tests/lang/struct_function_parameters.meh"
	sh "$root/tests/toolchain/struct_global_defaults_test.sh" "$self"
	sh "$root/tests/toolchain/class_constructor_test.sh" "$self" "$root/stdlib"
	sh "$root/tests/toolchain/gooey_regressions_test.sh" "$self" "$root/stdlib"
	build_and_run "$seed" float-multireturn "$root/tests/lang/float_multireturn.meh"
	build_and_run "$self" float-multireturn "$root/tests/lang/float_multireturn.meh"
	build_and_run "$seed" constant-expression-depth "$root/tests/lang/constant_expression_depth.meh"
	build_and_run "$self" constant-expression-depth "$root/tests/lang/constant_expression_depth.meh"
	build_and_run "$seed" toplevel-divmod "$root/tests/lang/toplevel_divmod.meh"
	build_and_run "$self" toplevel-divmod "$root/tests/lang/toplevel_divmod.meh"
	build_and_run "$seed" iface-field-ownership "$root/tests/lang/iface_field_ownership.meh"
	build_and_run "$self" iface-field-ownership "$root/tests/lang/iface_field_ownership.meh"
	# ret f() multi-value forwarding is self-hosted only.
	build_and_run "$self" ret-forward "$root/tests/lang/ret_forward.meh"
	build_and_run "$seed" blank-identifier "$root/tests/lang/blank_identifier.meh"
	build_and_run "$self" blank-identifier "$root/tests/lang/blank_identifier.meh"
	build_and_run "$seed" narrow-integers "$root/tests/lang/narrow_integers.meh"
	build_and_run "$self" narrow-integers "$root/tests/lang/narrow_integers.meh"
	# Compound assignment on members, indexes and strings is self-hosted only.
	build_and_run "$self" compound-assign "$root/tests/lang/compound_assign.meh"
	chunk_fields
	# String slicing is self-hosted only.
	build_and_run "$self" string-slice "$root/tests/lang/string_slice.meh"
	# Trailing commas in collection and argument lists are self-hosted only.
	build_and_run "$self" multiline-literals "$root/tests/lang/multiline_literals.meh"
}

chunk_match()
{
	build_and_run "$seed" match-forms "$root/tests/lang/match_forms.meh"
	build_and_run "$self" match-forms "$root/tests/lang/match_forms.meh"
	build_and_run "$self" match-variant "$root/tests/lang/match_variant.meh"
	build_and_run "$self" variant-three-fields "$root/tests/lang/variant_three_fields.meh"
	build_and_run "$self" variant-match-expressions "$root/tests/lang/variant_match_expressions.meh"
	build_and_run "$self" variant-payload-bindings "$root/tests/lang/variant_payload_bindings.meh"
	build_and_run "$self" variant-equality-subject "$root/tests/lang/variant_equality_subject.meh"
	build_and_run "$self" variant-zero-defaults "$root/tests/lang/variant_zero_defaults.meh"
}

chunk_generics()
{
	build_and_run "$self" generic-module "$root/tests/toolchain/generic_module_inference.meh"
	build_and_run "$self" generic-constraints "$root/tests/lang/generic_constraints.meh"

	if env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="$tmp/generic-constraint-reject-cache" "$self" check \
		--stdlib "$root/stdlib" "$root/tests/lang/generic_constraints_reject.meh" >"$tmp/generic-constraints-reject.log" 2>&1; then
		cat "$tmp/generic-constraints-reject.log" >&2
		fail "stage-2 generic constraint reject fixture was accepted"
	fi
	for phrase in "unknown generic constraint 'ordinal'" "does not satisfy 'signed'" \
		"requires an integer generic constraint" "requires a numeric generic constraint" \
		"unknown type property 'T.nope'"; do
		grep -Fq "$phrase" "$tmp/generic-constraints-reject.log" \
			|| fail "stage-2 generic constraint diagnostic missing: $phrase"
	done
}

chunk_selfhost()
{
	if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/mathpkg-seed-cache" "$seed" check \
		--stdlib "$root/stdlib" "$root/tests/toolchain/mathpkg.meh" >"$tmp/mathpkg-seed.log" 2>&1; then
		cat "$tmp/mathpkg-seed.log" >&2
		fail "stage-1 math package check failed"
	fi
	run_self_test mathpkg "$root/tests/toolchain/mathpkg.meh"
	run_self_test sortpkg "$root/tests/toolchain/sortpkg.meh"

	if ! MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/timenumpkg-seed-cache" "$seed" check \
			--stdlib "$root/stdlib" "$root/tests/toolchain/timenumpkg.meh" >"$tmp/timenumpkg-seed.log" 2>&1; then
		cat "$tmp/timenumpkg-seed.log" >&2
		fail "stage-1 time/number package check failed"
	fi
	run_self_test timenumpkg "$root/tests/toolchain/timenumpkg.meh"
	# Match expressions with type and result patterns are self-hosted only.
	run_self_test match-refactor "$root/tests/toolchain/match_refactor.meh"
	# A local declared in both branches of an if is self-hosted only.
	run_self_test branch-locals "$root/tests/lang/branch_locals.meh"
	run_self_test select-interface "$root/tests/lang/select_interface.meh"
	# A typed branch local stays scoped to its branch after the if.
	if env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_CACHE_DIR="$tmp/branch-scope-reject-cache" "$self" check \
			--stdlib "$root/stdlib" "$root/tests/lang/branch_scope_reject.meh" >"$tmp/branch-scope-reject.log" 2>&1; then
		cat "$tmp/branch-scope-reject.log" >&2
		fail "typed branch-scope reject fixture was accepted"
	fi
	if ! grep -Fq "unknown variable 'e'" "$tmp/branch-scope-reject.log"; then
		cat "$tmp/branch-scope-reject.log" >&2
		fail "typed branch-scope reject fixture lost its scope diagnostic"
	fi
	# A test directory with several files is one suite, not duplicate functions.
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_CACHE_DIR="$tmp/harness-multifile-cache" "$self" test --static-runtime --static-stdlib \
			--stdlib "$root/stdlib" "$root/tests/lang/harness_multifile" >"$tmp/harness-multifile.log" 2>&1; then
		cat "$tmp/harness-multifile.log" >&2
		fail "multi-file test directory failed"
	fi
	if ! grep -Fq "ok testAlpha" "$tmp/harness-multifile.log" || ! grep -Fq "ok testBeta" "$tmp/harness-multifile.log"; then
		cat "$tmp/harness-multifile.log" >&2
		fail "multi-file test directory did not run every file"
	fi
}

compile_only()
{
	compiler=$1
	source=$2
	if [ "$compiler" = "$seed" ]; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/http-seed-cache" "$compiler" check --stdlib "$root/stdlib" "$source" >/dev/null
		return
	fi
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
		MEH_CACHE_DIR="$tmp/http-self-cache" "$compiler" check --stdlib "$root/stdlib" "$source" >/dev/null
}

chunk_http()
{
	compile_only "$seed" "$root/tests/lang/http_tls_function_type.meh"
	compile_only "$self" "$root/tests/lang/http_tls_function_type.meh"

	for fixture in http_stream http_router http2pkg; do
		compile_only "$seed" "$root/tests/toolchain/$fixture.meh"
		run_self_test "$fixture" "$root/tests/toolchain/$fixture.meh"
	done
}

check_unused()
{
	compiler=$1
	log=$2
	if [ "$compiler" = "$seed" ]; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/unused-seed-cache" "$compiler" check \
			--stdlib "$root/stdlib" "$root/tests/check/unused_branch.meh" >"$log" 2>&1
		return
	fi
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		MEH_CACHE_DIR="$tmp/unused-self-cache" "$compiler" check \
		--stdlib "$root/stdlib" "$root/tests/check/unused_branch.meh" >"$log" 2>&1
}

assert_unused_diagnostics()
{
	log=$1
	label=$2
	if grep -Fq "unused variable 'counter'" "$log"; then
		cat "$log" >&2
		fail "$label reported a used variable as unused"
	fi
	if ! grep -Fq "unused variable 'neverUsed'" "$log"; then
		cat "$log" >&2
		fail "$label lost the genuine unused-variable warning"
	fi
}

chunk_unused()
{
	check_unused "$seed" "$tmp/unused-seed.log"
	assert_unused_diagnostics "$tmp/unused-seed.log" "stage-1"
	check_unused "$self" "$tmp/unused-self.log"
	assert_unused_diagnostics "$tmp/unused-self.log" "self-hosted"
}

chunk_all()
{
	chunk_core
	chunk_match
	chunk_generics
	chunk_selfhost
	chunk_http
	chunk_unused
}

# Keep explicit LLVM controls opt-in so the default suite can use native tools.
chunk_fields()
{
	build_and_run "$self" evaluation-order "$root/tests/lang/evaluation_order.meh"
	build_and_run "$self" compound-field-order "$root/tests/lang/compound_field_order.meh"
	build_and_run "$self" compound-field-cancel "$root/tests/lang/compound_field_cancel.meh"
	build_and_run "$self" argument-temporary-cancel "$root/tests/lang/argument_temporary_cancel.meh"
	build_and_run "$self" argument-temporary-cancel-manual "$root/tests/lang/argument_temporary_cancel_manual"
}

chunk_llvm_fields()
(
	export MEH_BACKEND=llvm
	chunk_fields
)

# chunk_parallel runs the independent chunks concurrently. They share the
# read-only self-hosted compiler and use their own temp and cache directories.
chunk_parallel()
{
	ensure_self
	pids=""
	for c in core match generics selfhost http unused; do
		sh "$0" "$c" &
		pids="$pids $!"
	done
	rc=0
	for p in $pids; do
		wait "$p" || rc=1
	done
	[ "$rc" -eq 0 ] || fail "one or more parallel chunks failed"
}

if [ "$#" -eq 0 ]; then
	set -- all
fi

for chunk in "$@"; do
	case "$chunk" in
	build) build_self ;;
	core) ensure_self; chunk_core ;;
	match) ensure_self; chunk_match ;;
	generics) ensure_self; chunk_generics ;;
	selfhost) ensure_self; chunk_selfhost ;;
	http) ensure_self; chunk_http ;;
	unused) ensure_self; chunk_unused ;;
	fields) ensure_self; chunk_fields ;;
	llvm-fields) ensure_self; chunk_llvm_fields ;;
	ownership) ensure_self; sh "$root/tests/toolchain/arm64_native_ownership_test.sh" "$self" ;;
	parallel) chunk_parallel ;;
	all) ensure_self; chunk_all ;;
	*) fail "unknown chunk '$chunk'" ;;
	esac
done

echo "lang_regressions: $* ok"
