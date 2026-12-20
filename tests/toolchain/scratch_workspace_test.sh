#!/bin/sh
set -eu
compiler=${1:?usage: scratch_workspace_test.sh COMPILER STDLIB}
stdlib=${2:?standard library required}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
case "$stdlib" in /*) ;; *) stdlib=$PWD/$stdlib ;; esac

work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-scratch-workspace.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then
		rm -rf "$work"
	else
		printf 'Scratch workspace test artefacts: %s\n' "$work" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export MEH_CACHE_DIR=$work/cache
export MEHPROCS=1
unset MEH_BACKEND
unset MEH_TMPDIR

cd "$work"
mkdir -p src tmp_lazy tmp_build tmp_custom tmp_saved tmp_sig
cat >src/ok.meh <<'MEH'
fn main() int64
{
	ret 0
}
MEH

cat >src/bad.meh <<'MEH'
fn main() int64
{
	ret unknownSymbol
}
MEH

count_workspaces() {
	dir=$1
	count=0
	for entry in "$dir"/mehc-*; do
		if [ -e "$entry" ]; then
			count=$((count + 1))
		fi
	done
	printf '%s\n' "$count"
}

# 1. Lazy creation: version and check create no scratch workspace.
TMPDIR=$work/tmp_lazy "$compiler" --version >/dev/null
TMPDIR=$work/tmp_lazy "$compiler" check --stdlib "$stdlib" src/ok.meh >/dev/null 2>&1
if [ "$(count_workspaces "$work/tmp_lazy")" != "0" ]; then
	printf 'FAIL: version/check created a scratch workspace\n' >&2
	exit 1
fi

# 2. Normal build and failed build both clean up their scratch workspace.
TMPDIR=$work/tmp_build "$compiler" build --stdlib "$stdlib" --runtime none src/ok.meh -o "$work/ok_bin" --force >/dev/null 2>&1
if [ "$(count_workspaces "$work/tmp_build")" != "0" ]; then
	printf 'FAIL: successful build leaked scratch workspace\n' >&2
	exit 1
fi

if TMPDIR=$work/tmp_build "$compiler" build --stdlib "$stdlib" --runtime none src/bad.meh -o "$work/bad_bin" --force >/dev/null 2>&1; then
	printf 'FAIL: bad.meh unexpectedly compiled\n' >&2
	exit 1
fi
if [ "$(count_workspaces "$work/tmp_build")" != "0" ]; then
	printf 'FAIL: failed build leaked scratch workspace\n' >&2
	exit 1
fi

# 3. MEH_TMPDIR overrides the temporary root and still cleans up by default.
MEH_TMPDIR=$work/tmp_custom TMPDIR=$work/tmp_lazy "$compiler" build --stdlib "$stdlib" --runtime none src/ok.meh -o "$work/custom_bin" --force >/dev/null 2>&1
if [ "$(count_workspaces "$work/tmp_custom")" != "0" ]; then
	printf 'FAIL: MEH_TMPDIR build leaked scratch workspace\n' >&2
	exit 1
fi
if [ "$(count_workspaces "$work/tmp_lazy")" != "0" ]; then
	printf 'FAIL: MEH_TMPDIR build wrote to TMPDIR\n' >&2
	exit 1
fi

# 4. --save-temps preserves the workspace under build/ (or $MEH_TMPDIR) and prints its path.
mkdir -p "$work/save_cwd"
(
	cd "$work/save_cwd"
	"$compiler" build --stdlib "$stdlib" --runtime none --save-temps "$work/src/ok.meh" -o "$work/saved_bin" --force >stdout 2>stderr
)
if ! grep -q '^saved temps in build/mehc-' "$work/save_cwd/stderr"; then
	printf 'FAIL: --save-temps did not report build/mehc-* path\n' >&2
	cat "$work/save_cwd/stderr" >&2
	exit 1
fi
if [ "$(count_workspaces "$work/save_cwd/build")" != "1" ]; then
	printf 'FAIL: --save-temps did not keep exactly one workspace under build/\n' >&2
	exit 1
fi

MEH_TMPDIR=$work/tmp_saved "$compiler" build --stdlib "$stdlib" --runtime none --save-temps "$work/src/ok.meh" -o "$work/saved_env_bin" --force >"$work/save_env.out" 2>"$work/save_env.err"
if ! grep -q "^saved temps in $work/tmp_saved/mehc-" "$work/save_env.err"; then
	printf 'FAIL: --save-temps with MEH_TMPDIR did not report expected path\n' >&2
	cat "$work/save_env.err" >&2
	exit 1
fi
if [ "$(count_workspaces "$work/tmp_saved")" != "1" ]; then
	printf 'FAIL: --save-temps with MEH_TMPDIR did not keep workspace\n' >&2
	exit 1
fi

# 5. emit-ir writes to stdout by default and creates no .ll file in source/cwd.
mkdir -p "$work/ir_cwd"
cat >"$work/ir_cwd/leaf.meh" <<'MEH'
fn answer() int64
{
	ret 42
}
MEH
(
	cd "$work/ir_cwd"
	"$compiler" emit-ir --stdlib "$stdlib" --freestanding --runtime none --target wasi/wasm32 leaf.meh >ir.out 2>ir.err
)
if [ -e "$work/ir_cwd/leaf.ll" ]; then
	printf 'FAIL: emit-ir without -o created leaf.ll in source directory\n' >&2
	exit 1
fi
if ! grep -q 'define ' "$work/ir_cwd/ir.out"; then
	printf 'FAIL: emit-ir without -o did not write LLVM IR to stdout\n' >&2
	exit 1
fi
"$compiler" emit-ir --stdlib "$stdlib" --freestanding --runtime none --target wasi/wasm32 "$work/ir_cwd/leaf.meh" -o "$work/ir_cwd/explicit.ll" >/dev/null 2>&1
if [ ! -s "$work/ir_cwd/explicit.ll" ]; then
	printf 'FAIL: emit-ir -o did not write explicit.ll\n' >&2
	exit 1
fi

# 6. Signal cleanup (SIGTERM) removes the active scratch workspace before exiting.
cat >"$work/src/slow_test.meh" <<'MEH'
@inc os
@inc test

fn testSlow(t:test.Tester)
{
	os.Sleep(15000)
	t.expect(true, "unreachable")
}
MEH
TMPDIR=$work/tmp_sig "$compiler" test --stdlib "$stdlib" "$work/src/slow_test.meh" >"$work/sig.out" 2>"$work/sig.err" &
pid=$!
waited=0
while [ "$waited" -lt 100 ]; do
	if [ "$(count_workspaces "$work/tmp_sig")" != "0" ]; then
		break
	fi
	if ! kill -0 "$pid" 2>/dev/null; then
		break
	fi
	sleep 0.1
	waited=$((waited + 1))
done
if [ "$(count_workspaces "$work/tmp_sig")" = "0" ]; then
	printf 'FAIL: slow_test did not create a scratch workspace before signal\n' >&2
	kill -9 "$pid" 2>/dev/null || true
	wait "$pid" 2>/dev/null || true
	exit 1
fi
kill -TERM "$pid" 2>/dev/null || true
sig_rc=0
wait "$pid" || sig_rc=$?
if [ "$sig_rc" = "0" ]; then
	printf 'FAIL: interrupted mehc exited with status 0\n' >&2
	exit 1
fi
if [ "$(count_workspaces "$work/tmp_sig")" != "0" ]; then
	printf 'FAIL: SIGTERM leaked scratch workspace in %s\n' "$work/tmp_sig" >&2
	ls -la "$work/tmp_sig" >&2
	exit 1
fi

# 7. CLI flags: -c/--emit-obj, --trace-phases, -j/--jobs, and --no-external-tools.
TMPDIR=$work/tmp_build "$compiler" build --stdlib "$stdlib" --runtime none -c -j 1 --trace-phases --no-external-tools src/ok.meh -o "$work/ok.o" --force >"$work/flags.out" 2>"$work/flags.err"
if [ ! -s "$work/ok.o" ]; then
	printf 'FAIL: -c/--emit-obj did not emit object file\n' >&2
	cat "$work/flags.err" >&2
	exit 1
fi
if ! grep -q '^MEH_PHASE BEGIN ' "$work/flags.err"; then
	printf 'FAIL: --trace-phases did not emit MEH_PHASE lines\n' >&2
	cat "$work/flags.err" >&2
	exit 1
fi
if [ "$(count_workspaces "$work/tmp_build")" != "0" ]; then
	printf 'FAIL: flag test leaked scratch workspace\n' >&2
	exit 1
fi

printf 'PASS: scratch workspace, --save-temps, emit-ir stdout, signal cleanup, and CLI flags\n'
