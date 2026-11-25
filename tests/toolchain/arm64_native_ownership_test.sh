#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_ownership_test.sh COMPILER [BUILD-ARG ...]}
shift
case "$(uname -s):$(uname -m)" in
	Darwin:arm64|Linux:aarch64|Linux:arm64) ;;
	*) printf 'ARM64 native ownership tests require Darwin or Linux ARM64\n' >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-ownership.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
unset MEH_BACKEND MEH_RUNTIME MEH_RUNTIME_LIB MEH_STDLIB MEH_STDLIB_LIB
export MEH_CACHE_DIR="$work/cache"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' >"$work/expected-leaks"

for mode in embedded shared; do
	for fixture in owned_results class_construction; do
		source="$root/tests/toolchain/fixtures/amd64_hosted/$fixture/main.meh"
		programme="$work/$fixture-$mode"
		if [ "$mode" = embedded ]; then
			"$compiler" build "$source" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$programme" "$@"
		else
			"$compiler" build "$source" --stdlib "$root/stdlib" --runtime full -o "$programme" "$@"
		fi
		(
			if [ "$mode" = shared ] && [ "$(uname -s)" = Linux ]; then
				provider=$(find "$MEH_CACHE_DIR" -type f -name libmeh_runtime_full.so)
				test -f "$provider"
				LD_LIBRARY_PATH="$(dirname "$provider")${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
				export LD_LIBRARY_PATH
			fi
			for workers in 1 4; do
				printf 'Native ARM64 %s with %s providers and %s workers\n' "$fixture" "$mode" "$workers"
				if ! MEHPROCS="$workers" MEH_LEAK=1 "$programme" >"$work/stdout" 2>"$work/stderr"; then
					cat "$work/stdout" "$work/stderr" >&2
					exit 1
				fi
				printf 'workers %s\n' "$workers" | cmp - "$work/stdout"
				cmp "$work/expected-leaks" "$work/stderr"
			done
		)
	done
done
