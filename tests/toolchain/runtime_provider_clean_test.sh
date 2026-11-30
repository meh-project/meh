#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: runtime_provider_clean_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-provider-clean.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"
	else printf 'Provider clean artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/project"
cat > "$tmp/project/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/provider-clean")
	b = p.Binary("demo")
	b.Source("main.meh")
	p.OutputDir("build")
	p.Directory("staged")
	mehk.AddProject(p)
}
EOF
printf 'fn main() {}\n' > "$tmp/project/main.meh"
# Independent provider images expose the policy markers used by discovery.
# They are deliberately outside the project: clean must never remove them.
mkdir "$tmp/installed"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
for library in runtime std; do
	symbol=mehfn.MehRuntimeDiagnostics
	[ "$library" != std ] || symbol=meh_std.MehStdDiagnostics
	cat > "$tmp/$library.s" <<EOF
.text
.p2align 2
.globl _$symbol
.globl _${symbol}Auto
_$symbol:
_${symbol}Auto:
	mov x0, #0
	ret
EOF
	MACOSX_DEPLOYMENT_TARGET=15.0 /usr/bin/as -arch arm64 -o "$tmp/$library.o" "$tmp/$library.s"
	set -- /usr/bin/ld -dylib -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -install_name "@rpath/libmeh_$library.dylib" -o "$tmp/installed/libmeh_$library.dylib" "$tmp/$library.o" -lSystem
	[ "$library" != std ] || set -- "$@" -needed_library "$tmp/installed/libmeh_runtime.dylib"
	"$@"
done
shasum -a 256 "$tmp/installed/"*.dylib > "$tmp/providers.sha256"
MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$root/stdlib" --static "$tmp/project"
mkdir -p "$tmp/project/staged/nested"
printf 'staged output\n' > "$tmp/project/staged/nested/data"
ln -s "$tmp/installed" "$tmp/project/staged/external"
for flavour in auto leak full; do
	dir="$tmp/project/build/darwin-arm64/$flavour"
	mkdir -p "$dir"
	printf 'user data\n' > "$dir/user.txt"
	for library in runtime std; do
		stem=meh_$library; [ "$flavour" = auto ] || stem=${stem}_$flavour
		printf 'generated image\n' > "$dir/lib$stem.dylib"
		printf 'generated header\n' > "$dir/$stem.h"
	done
done
printf 'user data\n' > "$tmp/project/build/darwin-arm64/user.txt"
find "$tmp/project" -name user.txt -exec shasum -a 256 {} + > "$tmp/users.sha256"
limit=$(command -v gtimeout || command -v timeout)
LIBRARY_PATH="$tmp/installed" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 2 30 "$compiler" clean --stdlib "$root/stdlib" "$tmp/project" > "$tmp/clean.log" 2>&1 || { cat "$tmp/clean.log" >&2; exit 1; }
shasum -a 256 -c "$tmp/providers.sha256"
[ ! -e "$tmp/project/demo" ] || { printf 'clean left declared executable\n' >&2; exit 1; }
[ -f "$tmp/project/staged/nested/data" ] && [ -L "$tmp/project/staged/external" ] || { printf 'clean removed user data in a declared directory\n' >&2; exit 1; }
shasum -a 256 -c "$tmp/users.sha256" > "$tmp/users.verify.log" 2>&1 || { cat "$tmp/users.verify.log" >&2; exit 1; }
test -f "$tmp/project/build/darwin-arm64/auto/libmeh_runtime.dylib"
MEH_CACHE_DIR="$tmp/cache" "$limit" -k 2 30 "$compiler" clean --stdlib "$root/stdlib" --force "$tmp/project" > "$tmp/force.log" 2>&1 || { cat "$tmp/force.log" >&2; exit 1; }
test ! -e "$tmp/project/build/darwin-arm64/auto/libmeh_runtime.dylib"
shasum -a 256 -c "$tmp/users.sha256" >/dev/null
# A generated-looking filename behind a build-directory symlink is external.
rm -rf "$tmp/project/build"
ln -s "$tmp/installed" "$tmp/project/build"
mkdir -p "$tmp/installed/darwin-arm64/auto"
printf 'external data\n' > "$tmp/installed/darwin-arm64/auto/libmeh_runtime.dylib"
shasum -a 256 "$tmp/installed/darwin-arm64/auto/libmeh_runtime.dylib" > "$tmp/symlink.sha256"
MEH_CACHE_DIR="$tmp/cache" "$limit" -k 2 30 "$compiler" clean --stdlib "$root/stdlib" --force "$tmp/project" > "$tmp/symlink.log" 2>&1 || { cat "$tmp/symlink.log" >&2; exit 1; }
shasum -a 256 -c "$tmp/symlink.sha256"
[ -L "$tmp/project/build" ] || { printf 'clean removed undeclared directory symlink\n' >&2; exit 1; }
# Single-file run outputs use the invocation name, including a source symlink.
mkdir -p "$tmp/file-project/build/run"
printf 'fn main() {}\n' > "$tmp/file-project/actual.meh"
ln -s actual.meh "$tmp/file-project/alias.meh"
(cd "$tmp/file-project"; MEH_CACHE_DIR="$tmp/cache" "$compiler" run --stdlib "$root/stdlib" --static alias.meh)
printf 'unrelated output\n' > "$tmp/file-project/build/run/actual"
shasum -a 256 "$tmp/file-project/build/run/actual" > "$tmp/file-output.sha256"
(cd "$tmp/file-project"; MEH_CACHE_DIR="$tmp/cache" "$limit" -k 2 30 "$compiler" clean alias.meh) > "$tmp/file-clean.log" 2>&1 || { cat "$tmp/file-clean.log" >&2; exit 1; }
[ ! -e "$tmp/file-project/build/run/alias" ] || { printf 'clean left invocation-named output\n' >&2; exit 1; }
shasum -a 256 -c "$tmp/file-output.sha256"
printf 'Provider clean: project outputs removed; installed providers, symlink targets and user files preserved\n'
