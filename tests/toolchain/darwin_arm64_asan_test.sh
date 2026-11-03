#!/bin/sh
set -eu
compiler=${1:?usage: darwin_arm64_asan_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_asan_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
perl=$(command -v perl || true)
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'darwin_arm64_asan_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] && [ -n "$perl" ] || {
	echo 'darwin_arm64_asan_test: compiler, stdlib, Perl and timeout are required' >&2
	exit 1
}
build_timeout=${MEH_ASAN_TEST_BUILD_TIMEOUT:-90}
case "$build_timeout" in ''|*[!0-9]*|0) echo 'MEH_ASAN_TEST_BUILD_TIMEOUT must be positive seconds' >&2; exit 2 ;; esac
llvm_only=${MEH_ASAN_TEST_LLVM_ONLY:-0}
case "$llvm_only" in 0) backends='darwin-arm64 llvm' ;; 1) backends=llvm ;; *) echo 'MEH_ASAN_TEST_LLVM_ONLY must be 0 or 1' >&2; exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixture="$root/tests/toolchain/fixtures/darwin_arm64_asan"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-arm64-asan.XXXXXX")
cleanup() { rc=$?; if [ "$rc" = 0 ]; then rm -rf "$tmp"; else echo "ASan artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'ASan safe memcpy ok\n' > "$tmp/expected-safe.stdout"
printf '==PID==ERROR: AddressSanitizer: heap-buffer-overflow\n' > "$tmp/expected-overflow.normalized"

for backend in $backends; do
	for mode in safe overflow; do
		binary="$tmp/$backend-$mode"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
			"$timeout" -k 5 "$build_timeout" "$compiler" build "$fixture/$mode.meh" -o "$binary" \
			--stdlib "$stdlib" --runtime full --sanitize=address --force \
			> "$tmp/$backend-$mode.build.log" 2>&1; then
			cat "$tmp/$backend-$mode.build.log" >&2
			echo "darwin_arm64_asan_test: $backend $mode sanitizer build failed" >&2
			exit 1
		fi
		if ! otool -L "$binary" > "$tmp/$backend-$mode.linked" 2>&1 ||
			! grep -Fq 'libclang_rt.asan_osx_dynamic.dylib' "$tmp/$backend-$mode.linked"; then
			cat "$tmp/$backend-$mode.linked" >&2
			echo "darwin_arm64_asan_test: $backend $mode binary does not link the Darwin ASan runtime" >&2
			exit 1
		fi
		set +e
		ASAN_OPTIONS=halt_on_error=1:abort_on_error=1 \
			"$timeout" -k 2 10 "$perl" -e \
			'my $program = shift @ARGV; system {$program} $program, @ARGV; my $status = $?; exit(($status & 127) ? 128 + ($status & 127) : $status >> 8);' \
			"$binary" > "$tmp/$backend-$mode.stdout" 2> "$tmp/$backend-$mode.stderr"
		rc=$?
		set -e
		if [ "$mode" = safe ]; then
			if [ "$rc" -ne 0 ] || ! cmp "$tmp/expected-safe.stdout" "$tmp/$backend-safe.stdout" ||
				[ -s "$tmp/$backend-safe.stderr" ]; then
				cat "$tmp/$backend-safe.stdout" "$tmp/$backend-safe.stderr" >&2
				echo "darwin_arm64_asan_test: $backend safe memcpy output/status differs (status $rc)" >&2
				exit 1
			fi
		else
			if [ "$rc" -ne 134 ] || [ -s "$tmp/$backend-overflow.stdout" ] ||
				! grep -Fq 'WRITE of size 16' "$tmp/$backend-overflow.stderr" ||
				! grep -Fq '8-byte region' "$tmp/$backend-overflow.stderr"; then
				cat "$tmp/$backend-overflow.stdout" "$tmp/$backend-overflow.stderr" >&2
				echo "darwin_arm64_asan_test: $backend overflow report/status differs (status $rc)" >&2
				exit 1
			fi
			grep -E '^==[0-9]+==ERROR: AddressSanitizer: heap-buffer-overflow' \
				"$tmp/$backend-overflow.stderr" | sed -E \
				's/^==[0-9]+==(ERROR: AddressSanitizer: heap-buffer-overflow).*/==PID==\1/' \
				> "$tmp/$backend-overflow.normalized"
			if ! cmp "$tmp/expected-overflow.normalized" "$tmp/$backend-overflow.normalized"; then
				diff -u "$tmp/expected-overflow.normalized" "$tmp/$backend-overflow.normalized" >&2 || true
				echo "darwin_arm64_asan_test: $backend did not produce the normalized heap-buffer-overflow report" >&2
				exit 1
			fi
		fi
	done
	mkdir -p "$tmp/$backend-shared"
	cat > "$tmp/$backend-shared/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/asan/shared")
	l = p.SharedLibrary("asan-shared")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
	cat > "$tmp/$backend-shared/exports.meh" <<'MEH'
@mod asanshared
fn AsanSharedValue() int64 { ret 42 }
MEH
	shared="$tmp/$backend-shared/libasan-shared.dylib"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-shared-cache" \
		"$timeout" -k 5 "$build_timeout" "$compiler" build "$tmp/$backend-shared" -o "$shared" \
		--stdlib "$stdlib" --static-runtime --static-stdlib --sanitize=address --force \
		> "$tmp/$backend-shared.build.log" 2>&1; then
		cat "$tmp/$backend-shared.build.log" >&2
		echo "darwin_arm64_asan_test: $backend shared-library sanitizer build failed" >&2
		exit 1
	fi
	if ! otool -L "$shared" > "$tmp/$backend-shared.linked" 2>&1 ||
		! grep -Fq 'libclang_rt.asan_osx_dynamic.dylib' "$tmp/$backend-shared.linked"; then
		cat "$tmp/$backend-shared.linked" >&2
		echo "darwin_arm64_asan_test: $backend shared library does not link the Darwin ASan runtime" >&2
		exit 1
	fi
	if [ "$backend" = darwin-arm64 ]; then
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-shared-cache" \
			"$timeout" -k 5 "$build_timeout" "$compiler" build "$tmp/$backend-shared" -o "$shared" \
			--stdlib "$stdlib" --static-runtime --static-stdlib --sanitize=address --force --verbose \
			> "$tmp/$backend-shared.warm.log" 2>&1; then
			cat "$tmp/$backend-shared.warm.log" >&2
			echo 'darwin_arm64_asan_test: direct warm shared-library build failed' >&2
			exit 1
		fi
		if grep -Eq '(^|[ /])(llvm-mc|opt|llc)([[:space:]]|$)' "$tmp/$backend-shared.warm.log"; then
			cat "$tmp/$backend-shared.warm.log" >&2
			echo 'darwin_arm64_asan_test: warm direct shared build invoked an LLVM code generator' >&2
			exit 1
		fi
	fi
done
if [ "$llvm_only" = 0 ]; then
	cmp "$tmp/darwin-arm64-safe.stdout" "$tmp/llvm-safe.stdout"
	printf 'darwin_arm64_asan_test: safe native memcpy output matches; both backends detect intercepted heap overflow with ASan\n'
else
	printf 'darwin_arm64_asan_test: LLVM ASan interceptor checks pass\n'
fi
