#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: c_borrowed_results_test.sh COMPILER STDLIB}
stdlib=${2:?usage: c_borrowed_results_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
linker=${MEH_C_BORROW_LINKER:-mld}
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-c-borrowed-results.XXXXXX")
cleanup() { rc=$?; if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'C borrowed-result artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixture="$root/tests/toolchain/fixtures/c_borrowed_results"
mkdir "$tmp/source"
cp "$fixture/pair.s" "$tmp/source/pair.s"
cat "$fixture/result_roots.s" >> "$tmp/source/pair.s"
cat "$fixture/handles.s" >> "$tmp/source/pair.s"
# The independent C ABI leaf is assembly only; no C compiler or header is used.
MACOSX_DEPLOYMENT_TARGET=15.0 /usr/bin/as -arch arm64 -o "$tmp/pair.o" "$tmp/source/pair.s"
for backend in native llvm negative; do
	mkdir "$tmp/$backend"
	cp "$fixture/$backend/main.meh" "$tmp/$backend/main.meh"
	cp -R "$fixture/cbridge" "$tmp/$backend/cbridge"
	cp -R "$fixture/derived" "$tmp/$backend/derived"
	cp -R "$fixture/ownership" "$tmp/$backend/ownership"
	cp -R "$fixture/result_roots" "$tmp/$backend/result_roots"
	cp -R "$fixture/handles" "$tmp/$backend/handles"
	cat > "$tmp/$backend/mehkfile" <<EOF
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/c-borrowed-results")
	b = p.Binary("c-borrowed-results")
	b.Source("main.meh")
	b.LinkFlags("release", "$tmp/pair.o")
	mehk.AddProject(p)
}
EOF
done
find "$tmp/source" "$tmp/native" "$tmp/llvm" "$tmp/negative" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/pair.o" >> "$tmp/frozen.sha256"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
if [ "${MEH_C_BORROW_NEGATIVE:-1}" = 1 ]; then
	if "$timeout" -k 2 30 "$compiler" check "$tmp/negative/main.meh" --stdlib "$stdlib" > "$tmp/negative.log" 2>&1; then
		printf 'borrowed C-copy return unexpectedly accepted\n' >&2
		exit 1
	fi
	if ! grep -F 'borrowed result cannot return a copied C ABI value' "$tmp/negative.log" > /dev/null; then
		cat "$tmp/negative.log" >&2
		exit 1
	fi
fi
failed=0
printf 'C borrowed result control ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in ${MEH_C_BORROW_BACKENDS:-native llvm}; do
	selection=; [ "$backend" != llvm ] || selection=llvm
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/$backend" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	for mode in ${MEH_C_BORROW_CASES:-copy raw-class raw-pair raw-interface owned-class owned-list owned-map boxes error nil-string temporary-scalar temporary-pair argument-invalidation string-invalidation many-arguments cancel-class cancel-record cancel-packed-record cancel-interface cancel-string result-root handles}; do
		status=0
		MEH_C_BORROW_CASE="$mode" MEH_LEAK=1 MEHPROCS=1 "$timeout" -k 2 15 "$tmp/program" > "$tmp/$backend-$mode.stdout" 2> "$tmp/$backend-$mode.stderr" || status=$?
		if [ "$status" != 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend-$mode.stdout" || ! cmp -s "$tmp/expected.stderr" "$tmp/$backend-$mode.stderr"; then
			printf 'C call ownership: %s/%s failed (status %s)\n' "$backend" "$mode" "$status" >&2
			cat "$tmp/$backend-$mode.stdout" "$tmp/$backend-$mode.stderr" >&2
			failed=1
		else
			printf 'C call ownership: %s/%s passed\n' "$backend" "$mode"
		fi
	done
	rm "$tmp/program"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
exit "$failed"
