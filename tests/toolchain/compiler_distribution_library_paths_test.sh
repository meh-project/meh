#!/bin/bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-compiler-library-paths.XXXXXX")
work=$(cd "$work" && pwd -P)
cleanup() { rc=$?; if [[ $rc == 0 ]]; then rm -rf "$work"; else echo "Compiler library path artefacts: $work" >&2; fi; }
trap cleanup EXIT
mkdir -p "$work/source/mehc" "$work/source/stdlib/os" "$work/stdlib"
# Keep the provider fixture to the programme/build-DSL dependency closure.
for module in runtime os io strings mehk ansi gzip deflate huffman checksum; do
	ln -s "$root/stdlib/$module" "$work/stdlib/$module"
done
# The small fixture has the same distribution identity and layout policy as
# the checkout, so both backend/linker paths can be exercised cheaply.
touch "$work/source/mehc/mehkfile" "$work/source/stdlib/os/os.meh"
cat > "$work/source/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/compiler-paths")
	b = p.Binary("mehc/mehc")
	b.Source("main.meh")
	p.OutputDir("generated")
	p.InstallBin("commands")
	p.InstallLib("providers")
	mehk.AddProject(p)
}
MEH
printf 'fn main() { println("compiler providers ok") }\n' > "$work/source/main.meh"
printf 'compiler providers ok\n' > "$work/expected"
check() {
	local executable=$1 expected=$2
	(cd /; env -u DYLD_LIBRARY_PATH -u DYLD_FALLBACK_LIBRARY_PATH DYLD_PRINT_LIBRARIES=1 \
		"$executable" > "$work/stdout" 2> "$work/loaded")
	cmp "$work/expected" "$work/stdout"
	for library in libmeh_runtime.dylib libmeh_std.dylib; do
		grep -F "$expected/$library" "$work/loaded" >/dev/null
	done
}
build() {
	if ! "$@" > "$work/build.log" 2>&1; then cat "$work/build.log" >&2; exit 1; fi
	if grep -Fq 'duplicate -rpath' "$work/build.log"; then cat "$work/build.log" >&2; exit 1; fi
}
for backend in '' llvm; do
	# Valid Mach-O images with missing provider exports model an incompatible
	# leftover generation. They
	# must remain untouched and must never be consulted before fresh providers.
	for library in libmeh_runtime.dylib libmeh_std.dylib; do
		printf 'int stale_provider(void) { return 0; }\n' | /usr/bin/clang -dynamiclib -x c - \
			-Wl,-install_name,@rpath/"$library" -o "$work/source/mehc/$library"
	done
	shasum -a 256 "$work/source/mehc/"*.dylib > "$work/stale.sha256"
	MEH_BACKEND="$backend" MEH_CACHE_DIR="$work/cache" build "$compiler" build "$work/source" \
		--stdlib "$work/stdlib" --force
	provider=$(find "$work/source/generated" -name libmeh_std.dylib -print)
	provider=${provider%/*}
	check "$work/source/mehc/mehc" "$provider"
	(cd "$work/source"; ./mehc/mehc > "$work/stdout")
	cmp "$work/expected" "$work/stdout"
	shasum -a 256 -c "$work/stale.sha256"
	cp -R "$work/source" "$work/relocated"
	check "$work/relocated/mehc/mehc" "$work/relocated/${provider#"$work/source/"}"
	mkdir -p "$work/install/commands" "$work/install/providers"
	cp "$work/source/mehc/mehc" "$work/install/commands/"
	cp "$provider/"*.dylib "$work/install/providers/"
	cp "$work/source/mehc/"*.dylib "$work/install/commands/"
	check "$work/install/commands/mehc" "$work/install/providers"
	# Ordinary applications retain adjacent-library priority and a canonical
	# absolute provider fallback when launched from a different directory.
	mkdir "$work/ordinary"
	printf 'fn main() { println("compiler providers ok") }\n' > "$work/ordinary/main.meh"
	DYLD_LIBRARY_PATH="$provider" MEH_BACKEND="$backend" MEH_CACHE_DIR="$work/cache" build "$compiler" build \
		"$work/ordinary/main.meh" --stdlib "$work/stdlib" -o "$work/ordinary/hello" --force
	check "$work/ordinary/hello" "$provider"
	cp "$provider/"*.dylib "$work/ordinary/"
	check "$work/ordinary/hello" "$work/ordinary"
	rm -r "$work/ordinary"
	# An explicit output still receives its existing library sidecars.
	mkdir "$work/explicit"
	MEH_BACKEND="$backend" MEH_CACHE_DIR="$work/cache" build "$compiler" build "$work/source" \
		--stdlib "$work/stdlib" -o "$work/explicit/mehc" --force
	cp -R "$work/explicit" "$work/standalone"
	check "$work/standalone/mehc" "$work/standalone"
	rm -r "$work/relocated" "$work/install" "$work/explicit" "$work/standalone"
done
echo 'Compiler distribution provider paths: ok'
