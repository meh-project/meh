#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_capture_owned_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?frozen standard library required}
cache=${3:-}
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
work=$(mktemp -d "$temporary_root/meh-owned-capture.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Owned capture artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
[ -n "$cache" ] || cache="$work/cache"
limit=$(command -v gtimeout || command -v timeout)
cp "$root/tests/toolchain/fixtures/process_capture_owned.meh" "$work/main.meh"
ruby -e 'File.binwrite(ARGV[0], "abcdefghijklmnop\n"*10000)' "$work/payload"
find "$stdlib" -type f -exec shasum -a 256 {} + > "$work/frozen.sha256"
shasum -a 256 "$compiler" "$work/main.meh" "$work/payload" >> "$work/frozen.sha256"
for backend in ${MEH_PROCESS_CAPTURE_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$limit" -k 5 90 "$compiler" build "$work/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$work/check" > "$work/$backend.build.log" 2>&1 || { cat "$work/$backend.build.log" >&2; exit 1; }
	MEH_LEAK=1 "$limit" -k 2 15 "$work/check" "$work/payload" > "$work/$backend.run.log" 2>&1 || { cat "$work/$backend.run.log" >&2; exit 1; }
	grep -Fxq 'ok owned child capture (24 checks)' "$work/$backend.run.log"
	grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/$backend.run.log"
	cat "$work/$backend.run.log"
	for policy in progress plain forward orchestrator disabled-orchestrator plain-zero; do
		set -- env -u MEHK_FORWARD_STDERR -u MEHK_PLAIN_OUTPUT -u MEHK_ORCHESTRATOR MEH_LEAK=1
		case "$policy" in
		plain) set -- "$@" MEHK_PLAIN_OUTPUT=1 ;;
		forward) set -- "$@" MEHK_FORWARD_STDERR= ;;
		orchestrator) set -- "$@" MEHK_PLAIN_OUTPUT=1 MEHK_ORCHESTRATOR=1 ;;
		disabled-orchestrator) set -- "$@" MEHK_PLAIN_OUTPUT=1 MEHK_ORCHESTRATOR=0 ;;
		plain-zero) set -- "$@" MEHK_PLAIN_OUTPUT=0 ;;
		esac
		"$@" "$limit" -k 2 15 "$work/check" "$work/payload" "$policy" > "$work/$backend-$policy.log" 2>&1 || { cat "$work/$backend-$policy.log" >&2; exit 1; }
		grep -Fq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/$backend-$policy.log"
		case "$policy" in
		progress|plain-zero) grep -Fxq 'capture-progress' "$work/$backend-$policy.log" ;;
		plain|disabled-orchestrator) ! grep -Fq 'capture-progress' "$work/$backend-$policy.log"; ! grep -Fq '[2K' "$work/$backend-$policy.log" ;;
		forward) grep -Fxq 'child-error' "$work/$backend-$policy.log" ;;
		orchestrator) grep -Fq '[2K' "$work/$backend-$policy.log" ;;
		esac
	done
	printf 'owned child capture: %s progress and forwarding policies passed\n' "$backend"
	rm "$work/check"
done
shasum -a 256 -c "$work/frozen.sha256" > "$work/frozen.verify.log"
