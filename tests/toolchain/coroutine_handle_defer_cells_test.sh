#!/bin/sh
set -eu
compiler=${1:?usage: coroutine_handle_defer_cells_test.sh COMPILER STDLIB}
stdlib=${2:?usage: coroutine_handle_defer_cells_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'coroutine_handle_defer_cells_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures="$root/tests/toolchain/fixtures/coroutine_handle_defer_cells"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-coroutine-handle-defer.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then rm -rf "$tmp"
	else echo "coroutine_handle_defer_cells_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'joined\n4\n3\n2\n1\ndetached\nmoved handle joined\nordinary joined\naliases joined\naliases joined\nblock joined\ncompleted wait\ncompleted wait\n13\n12\n11\n22\n21\nwaiting on borrowed task\nborrowed loop callback returned\nconditional deferred borrow ok\ncoroutine handle defer cells ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
backends=llvm
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) backends='darwin-arm64 llvm' ;; esac
for backend in $backends; do
	root_source="$fixtures/manual_take_root_defer/main.meh"
	for operation in check build; do
		set -- "$root_source" --stdlib "$stdlib"
		if [ "$operation" = build ]; then set -- "$@" --runtime full --static-runtime --static-stdlib --force -o "$tmp/$backend-manual_take_root_defer"; fi
		log="$tmp/$backend-manual_take_root_defer-$operation.log"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-manual_take_root_defer" "$timeout" -k 5 90 "$compiler" "$operation" "$@" > "$log" 2>&1; then
			cat "$log" >&2
			echo "coroutine_handle_defer_cells_test: $backend $operation rejected non-loop take capture" >&2
			exit 1
		fi
	done
	for sanitizer in none address undefined thread; do
		label="$backend-$sanitizer"
		set -- "$fixtures/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/$label"
		if [ "$sanitizer" != none ]; then set -- "$@" "--sanitize=$sanitizer"; fi
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$label" "$timeout" -k 5 120 "$compiler" build "$@" > "$tmp/$label.build.log" 2>&1; then
			cat "$tmp/$label.build.log" >&2
			echo "coroutine_handle_defer_cells_test: $label build failed" >&2
			exit 1
		fi
		if ! MEH_LEAK=1 MEHPROCS=1 "$timeout" -k 5 20 "$tmp/$label" > "$tmp/$label.stdout" 2> "$tmp/$label.stderr"; then
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "coroutine_handle_defer_cells_test: $label execution failed" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$label.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$label.stderr"; then
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "coroutine_handle_defer_cells_test: $label output or leak report differs" >&2
			exit 1
		fi
	done
	for name in double_wait alias_wait borrowed_owner borrowed_detach moved_borrowed_owner outer_handle outer_alias repeated_defer repeated_alias reassigned_handle consumed_alias same_callback_double_wait manual_missing_registration manual_missing_completion manual_early_return manual_double_wait manual_borrowed_owner manual_borrowed_fallback manual_conditional_wait manual_take_capture manual_take_alias_capture; do
		case "$name" in
			double_wait|alias_wait) diagnostic="moved value 'handle'" ;;
			same_callback_double_wait|manual_double_wait) diagnostic="moved value 'alias'" ;;
			manual_missing_registration|manual_missing_completion|manual_early_return|manual_borrowed_fallback|manual_conditional_wait) diagnostic="coroutine handle 'handle' is not completed in manual function" ;;
			manual_borrowed_owner) diagnostic="cannot destroy 'owner' while it is borrowed" ;;
			manual_take_capture) diagnostic="manual loop defer cannot capture unsupported take-owned parameter 'owner'" ;;
			manual_take_alias_capture) diagnostic="manual loop defer cannot capture unsupported take-owned parameter 'owner'" ;;
			borrowed_owner) diagnostic="cannot destroy 'owner' while it is borrowed" ;;
			borrowed_detach) diagnostic='borrowed value cannot escape through detached coroutine' ;;
			moved_borrowed_owner) diagnostic="cannot destroy 'owner' while it is borrowed" ;;
			outer_handle|outer_alias) diagnostic='ordinary loop defer requires a coroutine handle declared in its loop body' ;;
			repeated_defer|repeated_alias) diagnostic='cannot be captured by multiple ordinary defers' ;;
			reassigned_handle) diagnostic='cannot reassign a coroutine handle after registering its ordinary defer' ;;
			consumed_alias) diagnostic='cannot consume a coroutine handle after registering its ordinary defer' ;;
		esac
		source="$fixtures/$name/main.meh"
		line=$(awk -v name="$name" '
			(name == "borrowed_owner" || name == "manual_borrowed_owner") && /free\(owner\)/ ||
			name == "reassigned_handle" && /handle = co/ ||
			name == "consumed_alias" && /^[ \t]*wait\(alias\)/ ||
			name == "manual_early_return" && /if.*ret/ ||
			name != "borrowed_owner" && name != "reassigned_handle" && name != "consumed_alias" && name != "manual_early_return" && /defer/ { line=NR }
			END { print line }' "$source")
		for operation in check build; do
			set -- "$source" --stdlib "$stdlib"
			if [ "$operation" = build ]; then set -- "$@" --runtime full --static-runtime --static-stdlib --force -o "$tmp/$backend-$name"; fi
			log="$tmp/$backend-$name-$operation.log"
			set +e
			MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$name" "$timeout" -k 5 90 "$compiler" "$operation" "$@" > "$log" 2>&1
			status=$?
			set -e
			if [ "$status" -eq 0 ] || [ "$status" -eq 124 ] || [ "$status" -eq 137 ] || [ -e "$tmp/$backend-$name" ] ||
				! grep -Fq "$source:$line:1: error:" "$log" || ! grep -Fq "$diagnostic" "$log"; then
				cat "$log" >&2
				echo "coroutine_handle_defer_cells_test: $backend $operation accepted or misdiagnosed $name" >&2
				exit 1
			fi
		done
	done
done
echo 'coroutine_handle_defer_cells_test: borrowed and repeated handles, callback completion, alias diagnostics and zero leaks pass'
