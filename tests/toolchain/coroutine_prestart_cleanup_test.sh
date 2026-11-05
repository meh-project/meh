#!/bin/bash
set -eo pipefail
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
backends=llvm
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) backends='native llvm' ;; esac
limit=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-prestart-cleanup.XXXXXX")
cleanup() {
	status=$?
	if [[ $status == 0 && ${MEH_KEEP_TEST_ARTIFACTS:-0} != 1 ]]; then rm -rf "$tmp"
	else printf 'Pre-start cleanup artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fixture="$root/tests/toolchain/fixtures/coroutine_prestart_cleanup/main.meh"
shasum -a 256 "$compiler" "$fixture" > "$tmp/frozen.sha256"
find "$stdlib" -type f -exec shasum -a 256 {} + >> "$tmp/frozen.sha256"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
shapes=${MEH_CAPTURE_SHAPES:-'class borrowed-class take string borrowed-string list borrowed-list record borrowed-record tuple wide interface receiver packed record-temp borrowed-record-temp map set tuple-interface interface-temp four closure closure-temp'}
run_case() {
	shape=$1; mode=$2; workers=$3
	stem="$tmp/$backend-$instrumentation-$workers-$shape-$mode"
	if ! MEHPROCS="$workers" MEH_LEAK=1 ASAN_OPTIONS=halt_on_error=1 TSAN_OPTIONS=halt_on_error=1 \
		"$limit" -k 2 30 "$tmp/program" "$shape" "$mode" > "$stem.stdout" 2> "$stem.stderr"; then
		cat "$stem.stdout" "$stem.stderr" >&2; exit 1
	fi
	[[ ! -s $stem.stdout ]] && cmp "$tmp/expected.stderr" "$stem.stderr"
}
for backend in $backends; do
	selected=; [[ $backend != llvm ]] || selected=llvm
	for instrumentation in ${MEH_CAPTURE_INSTRUMENTATION:-none address thread}; do
		options=(--opt=balanced)
		[[ $instrumentation == none ]] || options+=(--sanitize="$instrumentation")
		if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmp/cache-$backend-$instrumentation" \
			"$limit" -k 5 600 "$compiler" build "$fixture" --stdlib "$stdlib" --runtime full \
			--static-runtime --static-stdlib --force "${options[@]}" -o "$tmp/program" > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2; exit 1
		fi
		for shape in $shapes; do run_case "$shape" prestart 1; done
		# Caller-owned aliases die after the wrapper's join, so use task-owned
		# captures when checking a destructor that parks and re-enters cancellation.
		for shape in class borrowed-class take list borrowed-list tuple wide record-temp borrowed-record-temp map interface-temp closure closure-temp; do
			run_case "$shape" destroy-park 1
		done
		for workers in 1 2 4 10; do
			for shape in $shapes; do
				for mode in race suspended normal; do run_case "$shape" "$mode" "$workers"; done
			done
		done
		printf 'PASS capture cleanup %s %s\n' "$backend" "$instrumentation"
	done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
