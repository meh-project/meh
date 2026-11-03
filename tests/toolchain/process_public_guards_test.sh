#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_public_guards_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-public.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Public process artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -RL "$stdlib" "$tmp/stdlib"
sed -e 's/os.SpawnConfiguredGroup(/processGuardSpawn(/g' -e 's/os.Environ()/processGuardEnviron()/g' \
	-e 's/os.WaitEvent(/processGuardWaitEvent(/g' -e 's/os.Signal(/processGuardSignal(/g' \
	-e 's/os.SignalGroup(/processGuardSignalGroup(/g' "$tmp/stdlib/process/process.meh" > "$tmp/process.meh"
mv "$tmp/process.meh" "$tmp/stdlib/process/process.meh"
for dependency in 'os.SpawnConfiguredGroup(' 'os.WaitEvent(' 'os.Signal(' 'os.SignalGroup('; do
	if grep -Fq "$dependency" "$tmp/stdlib/process/process.meh"; then echo 'Unsubstituted process dependency' >&2; exit 1; fi
done
cp "$root/tests/toolchain/fixtures/process_public_probe.meh" "$tmp/stdlib/process/"
cp "$root/tests/toolchain/fixtures/process_public_guards.meh" "$tmp/main.meh"
mkdir "$tmp/lookup"
printf '#!/bin/sh\nexit 0\n' > "$tmp/lookup/tool"
chmod 700 "$tmp/lookup/tool"
export MEH_CACHE_DIR="${MEH_PROCESS_CACHE_DIR:-$tmp/cache}"
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$tmp/stdlib" --runtime full --static-runtime --static-stdlib $linker --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" "$tmp/lookup" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok public process contracts (51 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	cat "$tmp/run.log"
	rm "$tmp/test"
	printf 'Public process contracts: %s passed\n' "$backend"
done
