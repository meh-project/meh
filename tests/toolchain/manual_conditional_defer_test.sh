#!/bin/sh
set -eu

compiler=${1:?usage: manual_conditional_defer_test.sh COMPILER STDLIB}
stdlib=${2:?usage: manual_conditional_defer_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'manual_conditional_defer_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/manual_conditional_defer/main.meh"
complementary_fixture="$root/tests/toolchain/fixtures/manual_conditional_defer/complementary_paths.meh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-manual-conditional-defer.XXXXXX")
cleanup()
{
	status=$?
	trap - EXIT
	if [ "$status" -eq 0 ]; then
		rm -rf "$tmp"
	else
		echo "manual_conditional_defer_test: failure artifacts preserved in $tmp" >&2
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf 'manual conditional defer ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
backends=llvm
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Darwin:aarch64) backends="$backends darwin-arm64" ;;
esac
for backend in $backends; do
	for sanitizer in none address undefined thread; do
		label="$backend-$sanitizer"
		set -- "$fixture" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force
		if [ "$sanitizer" != none ]; then set -- "$@" "--sanitize=$sanitizer"; fi
		set -- "$@" -o "$tmp/$label"
		if MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$label-cache" "$timeout" -k 5 120 "$compiler" build "$@" >"$tmp/$label.build.log" 2>&1; then :
		else
			cat "$tmp/$label.build.log" >&2
			echo "manual_conditional_defer_test: $label build failed" >&2
			exit 1
		fi
		if MEH_LEAK=1 "$timeout" -k 5 20 "$tmp/$label" >"$tmp/$label.stdout" 2>"$tmp/$label.stderr"; then :
		else
			rc=$?
			cat "$tmp/$label.stdout" "$tmp/$label.stderr" >&2
			echo "manual_conditional_defer_test: $label exited with status $rc" >&2
			exit 1
		fi
		if ! cmp "$tmp/expected.stdout" "$tmp/$label.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$label.stderr"; then
			diff -u "$tmp/expected.stdout" "$tmp/$label.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$label.stderr" >&2 || true
			echo "manual_conditional_defer_test: $label output or leak report differs" >&2
			exit 1
		fi
		complementary_label="$label-complementary"
		set -- "$complementary_fixture" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force
		if [ "$sanitizer" != none ]; then set -- "$@" "--sanitize=$sanitizer"; fi
		set -- "$@" -o "$tmp/$complementary_label"
		if MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$complementary_label-cache" "$timeout" -k 5 120 "$compiler" build "$@" >"$tmp/$complementary_label.build.log" 2>&1; then :
		else
			cat "$tmp/$complementary_label.build.log" >&2
			echo "manual_conditional_defer_test: $complementary_label build failed" >&2
			exit 1
		fi
		printf 'manual complementary defer paths ok\n' > "$tmp/complementary.expected.stdout"
		if MEH_LEAK=1 "$timeout" -k 5 20 "$tmp/$complementary_label" >"$tmp/$complementary_label.stdout" 2>"$tmp/$complementary_label.stderr"; then :
		else
			rc=$?
			cat "$tmp/$complementary_label.stdout" "$tmp/$complementary_label.stderr" >&2
			echo "manual_conditional_defer_test: $complementary_label exited with status $rc" >&2
			exit 1
		fi
		if ! cmp "$tmp/complementary.expected.stdout" "$tmp/$complementary_label.stdout" || ! cmp "$tmp/expected.stderr" "$tmp/$complementary_label.stderr"; then
			diff -u "$tmp/complementary.expected.stdout" "$tmp/$complementary_label.stdout" >&2 || true
			diff -u "$tmp/expected.stderr" "$tmp/$complementary_label.stderr" >&2 || true
			echo "manual_conditional_defer_test: $complementary_label output or leak report differs" >&2
			exit 1
		fi
	done
done

cat > "$tmp/live_path.meh" <<'EOF'
@manual
fn livePath(flag:bool)
{
	owner = new Object
	if flag { defer { free(owner) } }
	ret
}
class Object {}
EOF
if MEH_CACHE_DIR="$tmp/live-path-cache" "$compiler" check --stdlib "$stdlib" "$tmp/live_path.meh" >"$tmp/live-path.log" 2>&1; then
	echo 'manual_conditional_defer_test: accepted a live owner on an unregistered path' >&2
	exit 1
fi
grep -Fq "owned value 'owner' is not destroyed before manual return" "$tmp/live-path.log" || {
	cat "$tmp/live-path.log" >&2
	echo 'manual_conditional_defer_test: missing live-owner diagnostic' >&2
	exit 1
}

cat > "$tmp/double_free.meh" <<'EOF'
class Object {}
@manual
fn doubleFree(flag:bool)
{
	owner = new Object
	if flag
	{
		defer { free(owner) }
		free(owner)
	}
	else { free(owner) }
	ret
}
EOF
if MEH_CACHE_DIR="$tmp/double-free-cache" "$compiler" check --stdlib "$stdlib" "$tmp/double_free.meh" >"$tmp/double-free.log" 2>&1; then
	echo 'manual_conditional_defer_test: accepted a double free across a conditional path' >&2
	exit 1
fi
grep -Fq "use of moved value 'owner'" "$tmp/double-free.log" || {
	cat "$tmp/double-free.log" >&2
	echo 'manual_conditional_defer_test: missing double-free diagnostic' >&2
	exit 1
}

cat > "$tmp/complementary_double_free.meh" <<'EOF'
class Object {}
fn consume(value:take Object) { free(value) }
@manual
fn complementaryDoubleFree(flag:bool)
{
	owner = new Object
	if flag { defer { consume(owner) } }
	if flag { consume(owner) }
	ret
}
EOF
if MEH_CACHE_DIR="$tmp/complementary-double-free-cache" "$compiler" check --stdlib "$stdlib" "$tmp/complementary_double_free.meh" >"$tmp/complementary-double-free.log" 2>&1; then
	echo 'manual_conditional_defer_test: accepted a same-path deferred and immediate transfer' >&2
	exit 1
fi
grep -Fq "use of moved value 'owner'" "$tmp/complementary-double-free.log" || {
	cat "$tmp/complementary-double-free.log" >&2
	echo 'manual_conditional_defer_test: missing complementary same-path moved-owner diagnostic' >&2
	exit 1
}

cat > "$tmp/complementary_after_mutation.meh" <<'EOF'
class Object {}
fn consume(value:take Object) { free(value) }
@manual
fn complementaryAfterMutation(flag:bool)
{
	owner = new Object
	if flag { defer { consume(owner) } }
	flag = !flag
	if !flag { consume(owner) }
	ret
}
EOF
if MEH_CACHE_DIR="$tmp/complementary-after-mutation-cache" "$compiler" check --stdlib "$stdlib" "$tmp/complementary_after_mutation.meh" >"$tmp/complementary-after-mutation.log" 2>&1; then
	echo 'manual_conditional_defer_test: correlated across a Boolean mutation' >&2
	exit 1
fi
grep -Fq "use of moved value 'owner'" "$tmp/complementary-after-mutation.log" || {
	cat "$tmp/complementary-after-mutation.log" >&2
	echo 'manual_conditional_defer_test: missing post-mutation moved-owner diagnostic' >&2
	exit 1
}

cat > "$tmp/merged_deferred_use_after_move.meh" <<'EOF'
class Object {}
fn consume(value:take Object) { free(value) }
@manual
fn mergedDeferredUseAfterMove(flag:bool)
{
	owner = new Object
	if flag { consume(owner) }
	defer { free(owner) }
	ret
}
EOF
if MEH_CACHE_DIR="$tmp/merged-deferred-use-after-move-cache" "$compiler" check --stdlib "$stdlib" "$tmp/merged_deferred_use_after_move.meh" >"$tmp/merged-deferred-use-after-move.log" 2>&1; then
	echo 'manual_conditional_defer_test: accepted a shared cleanup after a conditional transfer' >&2
	exit 1
fi
grep -Fq "use of moved value 'owner'" "$tmp/merged-deferred-use-after-move.log" || {
	cat "$tmp/merged-deferred-use-after-move.log" >&2
	echo 'manual_conditional_defer_test: missing merged-cleanup moved-owner diagnostic' >&2
	exit 1
}

cat > "$tmp/returned_freed.meh" <<'EOF'
class Object {}
@manual
fn returnedFreed(flag:bool) Object
{
	owner = new Object
	if flag { defer { free(owner) } } else { defer { free(owner) } }
	ret owner
}
EOF
if MEH_CACHE_DIR="$tmp/returned-freed-cache" "$compiler" check --stdlib "$stdlib" "$tmp/returned_freed.meh" >"$tmp/returned-freed.log" 2>&1; then
	echo 'manual_conditional_defer_test: returned a value freed by deferred cleanup' >&2
	exit 1
fi
grep -Fq "use of moved value 'owner'" "$tmp/returned-freed.log" || {
	cat "$tmp/returned-freed.log" >&2
	echo 'manual_conditional_defer_test: missing returned-after-free diagnostic' >&2
	exit 1
}

cat > "$tmp/branch_local_live.meh" <<'EOF'
class Object {}
@manual
fn branchLocalLive(flag:bool)
{
	if flag { owner = new Object }
}
EOF
if MEH_CACHE_DIR="$tmp/branch-local-live-cache" "$compiler" check --stdlib "$stdlib" "$tmp/branch_local_live.meh" >"$tmp/branch-local-live.log" 2>&1; then
	echo 'manual_conditional_defer_test: accepted a branch-local owner without cleanup' >&2
	exit 1
fi
grep -Fq "owned value 'owner' is not destroyed in manual function" "$tmp/branch-local-live.log" || {
	cat "$tmp/branch-local-live.log" >&2
	echo 'manual_conditional_defer_test: missing branch-local ownership diagnostic' >&2
	exit 1
}

cat > "$tmp/branch_local_conditional_live.meh" <<'EOF'
class Object {}
@manual
fn branchLocalConditionalLive(flag:bool, cleanup:bool)
{
	if flag
	{
		owner = new Object
		if cleanup { defer { free(owner) } }
	}
}
EOF
if MEH_CACHE_DIR="$tmp/branch-local-conditional-live-cache" "$compiler" check --stdlib "$stdlib" "$tmp/branch_local_conditional_live.meh" >"$tmp/branch-local-conditional-live.log" 2>&1; then
	echo 'manual_conditional_defer_test: accepted a nested path without branch-local cleanup' >&2
	exit 1
fi
grep -Fq "owned value 'owner' is not destroyed in manual function" "$tmp/branch-local-conditional-live.log" || {
	cat "$tmp/branch-local-conditional-live.log" >&2
	echo 'manual_conditional_defer_test: missing nested branch-local ownership diagnostic' >&2
	exit 1
}

echo 'manual_conditional_defer_test: conditional cleanup and ownership diagnostics pass'
