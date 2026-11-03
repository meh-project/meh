#!/bin/sh
# Run on Linux amd64 against an object emitted by amd64_elf_output.meh with
# MEH_AMD64_ELF_RUNTIME set. The producer may run on another host.
set -eu
object=${1:?usage: amd64_elf_linux_test.sh runtime.o [fixture-directory]}
fixtures=${2:-$(CDPATH= cd -- "$(dirname -- "$0")/amd64_elf_output" && pwd)}
[ "$(uname -s)/$(uname -m)" = Linux/x86_64 ] || { echo 'requires Linux amd64' >&2; exit 1; }
cc=${CC:-cc}
ar=${AR:-ar}
timeout=${TIMEOUT:-timeout}
tmp=$(mktemp -d /tmp/meh-amd64-elf-linux.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Linux ELF artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2
		exit 1
	fi
}
execute() {
	run "$timeout" 30 "$1"
	[ "$(cat "$tmp/command.log")" = 'amd64 ELF C ABI, data and TLS passed' ] || {
		cat "$tmp/command.log" >&2; exit 1;
	}
}
"$cc" --version | head -1
run "$cc" -O2 -fPIC -c "$fixtures/runtime_provider.c" -o "$tmp/provider.o"
run "$cc" -c "$fixtures/runtime_probe.s" -o "$tmp/probe.o"
run "$cc" -O2 -fPIE -pthread -c "$fixtures/runtime_driver.c" -o "$tmp/driver.o"
for mode in pie no-pie; do
	run "$cc" "-$mode" -pthread -Wl,--gc-sections "$tmp/driver.o" "$object" "$tmp/provider.o" "$tmp/probe.o" -o "$tmp/program"
	execute "$tmp/program"
	printf 'native ELF %s: C ABI, data and TLS passed\n' "$mode"
done
run "$ar" rcs "$tmp/libnative.a" "$object"
run "$cc" -pie -pthread "$tmp/driver.o" "$tmp/libnative.a" "$tmp/provider.o" "$tmp/probe.o" -o "$tmp/archive"
execute "$tmp/archive"
run "$cc" -shared -Wl,-z,defs "$object" "$tmp/provider.o" "$tmp/probe.o" -o "$tmp/libnative.so"
run "$cc" -pie -pthread "$tmp/driver.o" -L"$tmp" -Wl,-rpath,"$tmp" -lnative -o "$tmp/shared"
execute "$tmp/shared"
printf 'native ELF archive and shared library: C ABI, data and TLS passed\n'
