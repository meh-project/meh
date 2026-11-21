#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_shared_stdlib_test.sh COMPILER TARGET [SYSROOT] [RUNNER]}
target=${2:?target required}
sysroot=${3:-}
runner=${4:-}
case "$target" in
	darwin/amd64|x86_64-apple-*) platform=darwin; suffix=dylib ;;
	linux/amd64|x86_64-linux-*) platform=linux; suffix=so ;;
	*) printf 'Expected a macOS or Linux AMD64 target\n' >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-stdlib.XXXXXX")
trap 'status=$?; if [ "$status" = 0 ]; then rm -rf "$work"; else printf "AMD64 standard-library test artefacts: %s\n" "$work" >&2; fi' EXIT
mkdir -p "$work/deny/bin" "$work/project/imported"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract llvm-ar; do ln -s blocked "$work/deny/bin/$tool"; done
export MEH_BACKEND=amd64-native MEH_AMD64_CALLABLE_ABI=checked MEH_AMD64_PIPELINE=registers
export MEH_LLVM_PREFIX="$work/deny" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache"
export PATH="$work/deny/bin:$PATH"
fixture="$root/tests/toolchain/fixtures/amd64_hosted"
cp "$fixture/main.meh" "$work/project/"
cp "$fixture/imported/"*.meh "$work/project/imported/"
cat > "$work/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	project = mehk.Project("example.test/amd64-shared-stdlib")
	binary = project.Binary("programme")
	binary.Source(".")
	mehk.AddProject(project)
}
MEH
set -- --target "$target" --runtime full --shared-runtime external --strip never
if [ -n "$sysroot" ]; then set -- "$@" --sysroot "$sysroot"; fi
if [ -n "${AMD64_HOSTED_CC:-}" ]; then set -- "$@" --cc "$AMD64_HOSTED_CC"; fi
if [ -n "${AMD64_HOSTED_LD:-}" ]; then set -- "$@" --linker "$AMD64_HOSTED_LD"; fi
"$compiler" build "$work/project" --stdlib "$root/stdlib" "$@" -o "$work/programme"
runtime=$(find "$work/project" -path "*/full/libmeh_runtime_full.$suffix")
stdlib=$(find "$work/project" -path "*/full/libmeh_std_full.$suffix")
test -f "$runtime" && test -f "$stdlib"
if [ "$platform" = darwin ]; then
	if [ "${AMD64_HOSTED_LD:-}" = mld ]; then
		for image in "$work/programme" "$runtime" "$stdlib"; do
			/usr/bin/codesign --verify --strict "$image"
			/usr/bin/dyld_info -validate_only "$image"
		done
	fi
	/usr/bin/nm -u "$work/programme" > "$work/imports"
else
	reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf "${AMD64_HOSTED_READELF:-}" "$target")
	"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
	awk '$7 == "UND" { print $8 }' "$work/symbols" > "$work/imports"
	"$reader" -d "$work/programme" "$stdlib" > "$work/dependencies"
	grep -q 'NEEDED.*\[libmeh_std_full.so\]' "$work/dependencies"
	grep -q 'NEEDED.*\[libmeh_runtime_full.so\]' "$work/dependencies"
	! grep -q TEXTREL "$work/dependencies"
fi
for symbol in meh_std.MehStdCheckedAMD64ABI mehfn.binary.Equal mehfn.os.Envstr; do
	grep -F "$symbol" "$work/imports" > /dev/null
done
for workers in 1 4 10; do
	status=0
	if [ -n "$runner" ]; then
		"$runner" "$work/programme" "$runtime" "$stdlib" "$workers" > "$work/result" || status=$?
	elif [ "$platform" = darwin ]; then
		MEH_HOSTED_VALUE='from environment' MEHPROCS=$workers DYLD_LIBRARY_PATH=$(dirname "$stdlib") \
			/usr/bin/arch -x86_64 "$work/programme" 'two words' 'å' > "$work/result" || status=$?
	else
		MEH_HOSTED_VALUE='from environment' MEHPROCS=$workers LD_LIBRARY_PATH=$(dirname "$stdlib") \
			"$work/programme" 'two words' 'å' > "$work/result" || status=$?
	fi
	test "$status" -eq 37
	grep -Fx 'hosted two words å' "$work/result"
done
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native AMD64 shared standard library passed on %s\n' "$target"
