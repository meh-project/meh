#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_shared_handles_test.sh COMPILER TARGET [SYSROOT] [RUNNER]}
target=${2:?native AMD64 target required}
sysroot=${3:-}
runner=${4:-}
case "$target" in
	darwin/amd64|x86_64-apple-*) suffix=dylib ;;
	linux/amd64|x86_64-linux-*|freebsd/amd64|freebsd/x86_64|x86_64-unknown-freebsd*) suffix=so ;;
	*) printf 'Expected macOS, Linux or FreeBSD AMD64\n' >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-shared-handles.XXXXXX")
trap 'rc=$?; if [ "$rc" = 0 ]; then rm -rf "$work"; else printf "AMD64 shared handle artefacts: %s\n" "$work" >&2; fi' EXIT
trap 'exit 1' HUP INT TERM
cp -R "$root/tests/toolchain/fixtures/amd64_shared_handles/." "$work/"
if [ "$suffix" = dylib ]; then
	sed 's/libtickets\.so/libtickets.dylib/' "$work/app/main.meh" > "$work/app/target.meh"
	mv "$work/app/target.meh" "$work/app/main.meh"
fi
mkdir "$work/deny"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
export MEH_BACKEND=amd64-native MEH_AMD64_CALLABLE_ABI=checked MEH_LEAK=1
export PATH="$work/deny:$PATH"
build() (
	# Report leaks from the consumer without instrumenting the compiler.
	unset MEH_LEAK
	source=$1; image=$2
	shift 2
	set -- build "$source" --stdlib "$root/stdlib" --target "$target" \
		--runtime full --static-stdlib --strip never --force -o "$image" "$@"
	if [ -n "$sysroot" ]; then set -- "$@" --sysroot "$sysroot"; fi
	if [ -n "${AMD64_HOSTED_CC:-}" ]; then set -- "$@" --cc "$AMD64_HOSTED_CC"; fi
	if [ -n "${AMD64_HOSTED_LD:-}" ]; then set -- "$@" --linker "$AMD64_HOSTED_LD"; fi
	"$compiler" "$@"
)
library="$work/libtickets.$suffix"
build "$work/provider" "$library"
"$compiler" lib abi "$library" > "$work/abi.json"
ruby -rjson - "$work/abi.json" <<'RUBY'
abi = JSON.parse(File.read(ARGV.fetch(0)))
deallocator = "meh.abi.#{abi.fetch('sharedAbi')}.tickets.drop.Ticket"
lanes = abi.fetch('functions').flat_map { |function| function.fetch('params') + function.fetch('results') }
handles = lanes.select { |lane| lane.fetch('kind') == 'handle' }
abort 'missing provider deallocator' unless handles.size == 4 && handles.all? { |lane| lane.fetch('deallocator') == deallocator }
RUBY
build "$work/app/main.meh" "$work/consumer"
runtime="$work/libmeh_runtime_full.$suffix"
test -f "$runtime"
rc=0
if [ -n "$runner" ]; then
	"$runner" "$work/consumer" "$runtime" "$library" > "$work/stdout" 2> "$work/stderr" || rc=$?
elif [ "$suffix" = dylib ]; then
	/usr/bin/arch -x86_64 "$work/consumer" > "$work/stdout" 2> "$work/stderr" || rc=$?
else
	"$work/consumer" > "$work/stdout" 2> "$work/stderr" || rc=$?
fi
if [ "$rc" != 42 ]; then
	cat "$work/stdout" "$work/stderr" >&2
	printf 'Shared ownership control exited %s, expected 42\n' "$rc" >&2
	exit 1
fi
grep -Fx 'native provider released all three tickets' "$work/stdout"
grep -Fx 'meh leak report: 0 object(s) never freed (0 bytes total)' "$work/stderr"
# Keep the dependency without calling it, so the runtime cohort check must
# reject the link independently of the managed-call checks.
head -n 1 "$work/app/main.meh" >"$work/app/duplicate-runtime.meh"
printf 'fn main() int64 { ret 42 }\n' >>"$work/app/duplicate-runtime.meh"
if build "$work/app/duplicate-runtime.meh" "$work/duplicate-runtime" --static-runtime > "$work/duplicate-runtime.log" 2>&1; then
	printf 'AMD64 consumer accepted multiple runtime owners\n' >&2; exit 1
fi
grep -Fq 'cannot prove a single runtime owner' "$work/duplicate-runtime.log"
test ! -e "$work/duplicate-runtime"
sed '/^fn dropLocally()/,$d' "$work/app/main.meh" > "$work/app/invalid.meh"
printf 'fn main() { value=new Ticket; _ = ConsumeTicket(value) }\n' >> "$work/app/invalid.meh"
if build "$work/app/invalid.meh" "$work/rejected" > "$work/rejected.log" 2>&1; then
	printf 'Consumer constructed an opaque provider handle\n' >&2; exit 1
fi
grep -Fq 'native opaque handles must be constructed by their shared library' "$work/rejected.log"
test ! -e "$work/rejected"
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native AMD64 shared ownership passed on %s\n' "$target"
