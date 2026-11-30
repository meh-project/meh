#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-call-contract.XXXXXX")
trap 'status=$?; if ((status == 0)) && [[ ${MEH_KEEP_TEST_ARTIFACTS:-} != 1 ]]; then rm -rf "$tmp"; else echo "call contract artefacts: $tmp" >&2; fi' EXIT
mkdir "$tmp/unit"
cp "$root"/mehc/*.meh "$tmp/unit/"
cp -R "$root/mehc/asm" "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/script-lib" "$root/mehc/mehkfile" "$tmp/unit/"
for dir in amd64 arm64 build platform targetimage tooling; do cp -R "$root/mehc/$dir" "$tmp/unit/"; done
cp "$root/tests/toolchain/fixtures/arm64_call_contract_unit.meh" "$tmp/unit/main.meh"
timeout_bin=$(command -v gtimeout || command -v timeout)
case "$(uname -s)" in Darwin) resource_flag=-l ;; *) resource_flag=-v ;; esac
for backend in '' llvm; do
	label=${backend:-native}
	if /usr/bin/time "$resource_flag" env MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" MEH_TRACE_PHASES=1 \
		"$timeout_bin" -k 5 600 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --static-runtime --static-stdlib -Obalanced --force -o "$tmp/test" \
		> "$tmp/$label.build.log" 2> "$tmp/$label.resources.log"; then :
	else
		status=$?
		cat "$tmp/$label.build.log" "$tmp/$label.resources.log" >&2
		if ((status == 124)); then echo "call contract: $label build exceeded the 600-second limit" >&2
		else echo "call contract: $label build failed (exit $status)" >&2; fi
		exit "$status"
	fi
	"$timeout_bin" -k 5 30 "$tmp/test" > "$tmp/$label.run.log" 2>&1 || { status=$?; cat "$tmp/$label.run.log" >&2; exit "$status"; }
	cat "$tmp/$label.run.log"
done
