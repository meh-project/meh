#!/bin/sh
set -eu
compiler=${1:?usage: function_name_identity_test.sh COMPILER STDLIB [CACHE]}
stdlib=${2:?usage: function_name_identity_test.sh COMPILER STDLIB [CACHE]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-function-names.XXXXXX")
cache=${3:-"$tmp/cache"}
ir_reader=
cleanup() {
	rc=$?
	if [ -n "$ir_reader" ]; then
		kill "$ir_reader" 2>/dev/null || true
		wait "$ir_reader" 2>/dev/null || true
	fi
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"; else echo "function name artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/function_name_identity" "$tmp/fixtures"
for variant in default explicit custom script library extern-library; do
	mkdir -p "$tmp/$variant"
	cp -R "$tmp/fixtures/helper" "$tmp/$variant/helper"
	case "$variant" in
		default) cp "$tmp/fixtures/main.meh" "$tmp/$variant/main.meh" ;;
		explicit) { printf '@mod main\n'; cat "$tmp/fixtures/main.meh"; } > "$tmp/$variant/main.meh" ;;
		custom) { printf '@mod primary\n'; cat "$tmp/fixtures/main.meh"; } > "$tmp/$variant/main.meh" ;;
		script|library|extern-library) cp "$tmp/fixtures/$variant.meh" "$tmp/$variant/main.meh" ;;
	esac
done
find "$tmp/fixtures" "$tmp/default" "$tmp/explicit" "$tmp/custom" "$tmp/script" "$tmp/library" "$tmp/extern-library" -type f \
	-exec shasum -a 256 {} + > "$tmp/frozen.sha256"
printf 'function name identity ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
printf '!<arch>\n' > "$tmp/archive.magic"
library_ir() {
	source=$1
	mkfifo "$tmp/ir.pipe"
	grep -E 'define internal void @mehfn\.helper\.main\(|declare void @main\(|call void @(main|meh\.user\.main)\(' \
		< "$tmp/ir.pipe" > "$tmp/library.ir.matches" &
	ir_reader=$!
	if ! MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" emit-ir "$source" \
		--stdlib "$stdlib" --runtime full --debug-info --force -o "$tmp/ir.pipe" > "$tmp/library.ir.log" 2>&1; then
		cat "$tmp/library.ir.log" >&2
		exit 1
	fi
	wait "$ir_reader"
	ir_reader=
	rm "$tmp/ir.pipe"
}
for backend in native llvm; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	for variant in default explicit custom script library extern-library; do
		output="$tmp/$backend-$variant"
		case "$variant" in *library) output="$output.a" ;; esac
		if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" build "$tmp/$variant/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$output" \
			> "$tmp/$backend-$variant.build.log" 2>&1; then
			cat "$tmp/$backend-$variant.build.log" >&2
			exit 1
		fi
		if [ "$variant" = library ] || [ "$variant" = extern-library ]; then
			dd if="$output" of="$tmp/actual.magic" bs=8 count=1 2>/dev/null
			cmp "$tmp/archive.magic" "$tmp/actual.magic"
			if [ "$backend" = llvm ]; then
				library_ir "$tmp/$variant/main.meh"
				if [ "$variant" = library ]; then
					grep -Fq 'define internal void @mehfn.helper.main(' "$tmp/library.ir.matches"
				else
					grep -Fq 'call void @main(' "$tmp/library.ir.matches"
					if grep -Fq 'call void @meh.user.main(' "$tmp/library.ir.matches"; then exit 1; fi
				fi
			fi
		else
			if ! MEH_LEAK=1 "$timeout" -k 2 20 "$output" > "$tmp/actual.stdout" 2> "$tmp/actual.stderr"; then
				cat "$tmp/actual.stdout" "$tmp/actual.stderr" >&2
				echo "$backend $variant execution failed" >&2
				exit 1
			fi
			cmp "$tmp/expected.stdout" "$tmp/actual.stdout"
			cmp "$tmp/expected.stderr" "$tmp/actual.stderr"
		fi
		rm "$output"
	done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.check.log"
echo 'function names: native/LLVM primary/runtime identities, callbacks, tasks, scripts and variant libraries pass'
