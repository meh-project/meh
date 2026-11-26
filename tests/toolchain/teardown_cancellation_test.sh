#!/bin/sh
set -eu
compiler=${1:?usage: teardown_cancellation_test.sh COMPILER STDLIB [native|llvm|all]}
stdlib=${2:?usage: teardown_cancellation_test.sh COMPILER STDLIB [native|llvm|all]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "${3:-native}" in native|all) backends='native' ;; llvm) backends='llvm' ;; *) exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-teardown-cancellation.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Teardown artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/teardown_cancellation" "$tmp/source"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
cases=${MEH_TEARDOWN_CASES:-'plain string-slice string-slice-temporary string-slice-field manual-string-slice manual-string-slice-field class class-pair record pair-assignment list interface-list interface-overwrite tuple-list tuple-overwrite map map-overwrite interface-map interface-map-overwrite tuple-map tuple-map-overwrite any any-record interface-channel tuple-channel manual-tuple manual-interface'}
case " $cases " in *' plain '*) ;; *) cases="plain $cases" ;; esac
failed=0
: > "$tmp/counts.tsv"
net_count() {
	awk -F '\t' -v backend="$1" -v shape="$2" -v mode="$3" '$1 == backend && $2 == shape && $3 == mode && $4 == 1 { print $7 }' "$tmp/counts.tsv"
}
for backend in $backends; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=--linker=/usr/bin/ld; fi
	if [ "$backend" = llvm ] && [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then linker="--linker=$MEH_TEST_LLVM_LINKER"; fi
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/source" \
		--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib "$linker" --force -o "$tmp/program" > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; failed=1; continue
	fi
	for shape in $cases; do
		for mode in resume cancel; do
			for iteration in 1 2 3; do
				stem=$backend-$shape-$mode-$iteration
				if ! MEH_LEAK=1 MEH_MEMORY_STATS=1 MEHPROCS=1 "$timeout" -k 2 15 "$tmp/program" "$shape" "$mode" > "$tmp/$stem.out" 2> "$tmp/$stem.err"; then
					echo "$backend/$shape/$mode failed" >&2; cat "$tmp/$stem.out" "$tmp/$stem.err" >&2; failed=1; continue
				fi
				if [ -s "$tmp/$stem.out" ] || ! awk '/^meh leak report: 0 object\(s\) never freed \(0 bytes total\)$/ { found += 1 } END { exit found != 1 }' "$tmp/$stem.err"; then
					echo "$backend/$shape/$mode output or leak check failed" >&2
					cat "$tmp/$stem.out" "$tmp/$stem.err" >&2; failed=1
				fi
				if ! counts=$(awk '/^meh memory stats: / { rows += 1; for (i = 1; i <= NF; i++) { split($i, field, "="); if (field[1] == "raw_allocs") allocations = field[2]; if (field[1] == "raw_frees") frees = field[2] } } END { if (rows != 1 || allocations == "" || frees == "") exit 1; print allocations "\t" frees "\t" allocations - frees }' "$tmp/$stem.err"); then
					echo "$backend/$shape/$mode memory statistics missing or duplicated" >&2
					cat "$tmp/$stem.err" >&2; failed=1; continue
				fi
				printf '%s\t%s\t%s\t%s\t%s\n' "$backend" "$shape" "$mode" "$iteration" "$counts" >> "$tmp/counts.tsv"
			done
			done
		done
	# Cancellation has its own runtime bookkeeping. Subtract the identical
	# plain parked-task control before attributing raw storage to teardown.
	plain_resume=$(net_count "$backend" plain resume)
	plain_cancel=$(net_count "$backend" plain cancel)
	if [ -z "$plain_resume" ] || [ -z "$plain_cancel" ]; then
		failed=1; rm "$tmp/program"; continue
	fi
	baseline=$((plain_cancel - plain_resume))
	for shape in $cases; do
		resume=$(net_count "$backend" "$shape" resume)
		cancel=$(net_count "$backend" "$shape" cancel)
		if [ -z "$resume" ] || [ -z "$cancel" ]; then failed=1; continue; fi
		if [ "$((cancel - resume))" -ne "$baseline" ]; then
			echo "$backend/$shape leaves raw storage after cancellation" >&2; failed=1
		fi
		awk -F '\t' -v backend="$backend" -v shape="$shape" '$1 == backend && $2 == shape { if ($3 == "resume" && $7 != resume && seen_resume) exit 1; if ($3 == "cancel" && $7 != cancel && seen_cancel) exit 1; if ($3 == "resume") { resume = $7; seen_resume = 1 } else { cancel = $7; seen_cancel = 1 } }' "$tmp/counts.tsv" || failed=1
	done
	rm "$tmp/program"
	printf 'Teardown cancellation: %s cases checked\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
exit "$failed"
