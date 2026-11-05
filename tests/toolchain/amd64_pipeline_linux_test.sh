#!/bin/sh
set -eu
objects=${1:?usage: amd64_pipeline_linux_test.sh OBJECT_DIRECTORY [FIXTURES]}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures=${2:-$root/tests/toolchain/fixtures/amd64_pipeline}
case "$(uname -s):$(uname -m)" in Linux:x86_64) ;; *) printf 'An amd64 Linux execution host is required\n' >&2; exit 1;; esac
tmp=$(mktemp -d /tmp/meh-amd64-pipeline-linux.XXXXXX)
cleanup() { result=$?; if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Pipeline Linux artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
run() { if ! "$@" > "$tmp/command.log" 2>&1; then cat "$tmp/command.log" >&2; exit 1; fi; }
run "${CC:-cc}" -O2 -Wall -Wextra -Werror -frounding-math "$fixtures/driver.c" "$objects/legacy.o" "$objects/local.o" "$objects/registers.o" -lm -o "$tmp/check"
run timeout -k 2 30 "$tmp/check"; cat "$tmp/command.log"
for pipeline in legacy local registers; do run "${CC:-cc}" -shared "$objects/$pipeline.o" -o "$tmp/lib$pipeline.so"; done
run "${CC:-cc}" -O2 -Wall -Wextra -Werror -frounding-math -DPIPELINE_INTERPOSITION "$fixtures/driver.c" "$fixtures/clobber.S" "$fixtures/observe.c" -L "$tmp" -llegacy -llocal -lregisters "-Wl,-rpath,$tmp" -lm -o "$tmp/interposition"
run timeout -k 2 30 "$tmp/interposition"; cat "$tmp/command.log"
printf 'AMD64 pipeline Linux shared interposition, caller clobbers, call order and alignment passed\n'
