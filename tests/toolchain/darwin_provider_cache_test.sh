#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler path required}
stdlib=${2:-"$root/stdlib"}
case "${3:-both}" in both) modes='internal external' ;; internal|external) modes=$3 ;; *) echo 'expected internal, external or both' >&2; exit 2 ;; esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-provider-cache.XXXXXX")
cleanup() { status=$?; if (( status == 0 )); then rm -rf "$tmp"; else echo "Provider cache artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
fail() { cat "$tmp/build.log" >&2; echo "$*" >&2; exit 1; }
sdk=$(xcrun --sdk macosx --show-sdk-path)
limit=$(command -v gtimeout || command -v timeout)
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
mkdir -p "$tmp/sdk/usr/lib" "$tmp/source" "$tmp/first" "$tmp/second" "$tmp/frameworks/Fixture.framework"
ln -s "$sdk/SDKSettings.json" "$tmp/sdk/SDKSettings.json"
ln -s "$sdk/System" "$tmp/sdk/System"
for path in "$sdk"/usr/lib/*; do ln -s "$path" "$tmp/sdk/usr/lib/${path##*/}"; done
cat > "$tmp/source/main.meh" <<'MEH'
extern fn fixtureValue() int64
fn main() int64 { ret fixtureValue() }
MEH
stub() {
	local path=$1 name=$2 symbol=$3
	cat > "$path" <<TBD
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '$name'
exports:
  - targets: [ arm64-macos ]
    symbols: [ $symbol ]
...
TBD
}
build() {
	cat > "$tmp/source/mehkfile" <<MEH
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/provider-cache")
	b = p.Binary("probe")
	b.Source("main.meh")
	b.LinkFlags("release", "$*")
	mehk.AddProject(p)
}
MEH
	"$limit" -k 5 30 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip always \
		--linker "$linker" --sysroot "$tmp/sdk" --macos-version "${minimum:-15.0}" -o "$tmp/app-$mode" --verbose > "$tmp/build.log" 2>&1
}
warm() {
	build "$@" || fail 'cold provider link failed'
	build "$@" || fail 'warm provider link failed'
	grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log" || fail 'unchanged providers did not reuse the cache'
}
reject_changed() {
	if build "$@"; then fail 'changed provider reused a successful artifact'; fi
	if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'changed provider reported a cache hit'; fi
	grep -Eiq 'undefined|not found' "$tmp/build.log" || fail 'changed provider failed for an unrelated reason'
}
export MEH_CACHE_DIR="$tmp/cache"
export MEH_BACKEND=
for mode in $modes; do
	linker=mld; if [ "$mode" = external ]; then linker=/usr/bin/ld; fi
	# Content replacement with unchanged source, options and selected path.
	stub "$tmp/sdk/usr/lib/libfixture.tbd" /usr/lib/libfixture.dylib _fixtureValue
	minimum=15.0
	warm -lfixture -Wl,-rpath,@loader_path -Wl,-platform_version,macos,15.0,27.0 -Wl,-dead_strip
	stub "$tmp/sdk/usr/lib/libfixture.tbd" /usr/lib/libfixture.dylib _differentValue
	reject_changed -lfixture -Wl,-rpath,@loader_path -Wl,-platform_version,macos,15.0,27.0 -Wl,-dead_strip
	# A new earlier candidate must invalidate even though the previous winner
	# and the ordered search options are unchanged.
	rm -f "$tmp/first/libfixture.tbd"
	stub "$tmp/second/libfixture.tbd" /usr/lib/libfixture.dylib _fixtureValue
	warm -L"$tmp/first" -L"$tmp/second" -lfixture
	stub "$tmp/first/libfixture.tbd" /usr/lib/libfixture.dylib _differentValue
	reject_changed -L"$tmp/first" -L"$tmp/second" -lfixture
	# Follow reexports, including changes below an unchanged root stub.
	cat > "$tmp/sdk/usr/lib/libfixture.tbd" <<'TBD'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libfixture.dylib
reexported-libraries:
  - targets: [ arm64-macos ]
    libraries: [ /usr/lib/libfixturechild.dylib ]
...
TBD
	stub "$tmp/sdk/usr/lib/libfixturechild.tbd" /usr/lib/libfixturechild.dylib _fixtureValue
	warm -lfixture
	stub "$tmp/sdk/usr/lib/libfixturechild.tbd" /usr/lib/libfixturechild.dylib _differentValue
	reject_changed -lfixture
	# Track active deployment-specific redirects with forwarded platform flags.
	cat > "$tmp/sdk/usr/lib/libfixture.tbd" <<'TBD'
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: /usr/lib/libfixture.dylib
exports:
  - targets: [ arm64-macos ]
    symbols: [ _fixtureValue, '$ld$previous$/usr/lib/libfixturechild.dylib$1.0$1$15.2$15.4$_fixtureValue$' ]
...
TBD
	stub "$tmp/sdk/usr/lib/libfixturechild.tbd" /usr/lib/libfixturechild.dylib _fixtureValue
	minimum=15.2
	warm -lfixture -Wl,-platform_version,macos,15.2,27.0
	stub "$tmp/sdk/usr/lib/libfixturechild.tbd" /usr/lib/libfixturechild.dylib _differentValue
	build -lfixture -Wl,-platform_version,macos,15.2,27.0 || fail 'active previous-library redirect failed'
	if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'active previous-library provider mutation reused an artifact'; fi
	# A forwarded deployment that disagrees with the target must never reuse
	# the successful artifact above or conceal linked-output validation.
	stub "$tmp/sdk/usr/lib/libfixturechild.tbd" /usr/lib/libfixturechild.dylib _fixtureValue
	minimum=15.0
	for attempt in 1 2; do
		if build -lfixture -Wl,-platform_version,macos,15.2,27.0; then fail 'mismatched forwarded deployment was accepted'; fi
		if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'mismatched deployment reused an artifact'; fi
		grep -Fq 'incompatible format, machine or image type' "$tmp/build.log" || fail 'deployment override failed for an unrelated reason'
	done
	# Framework text-stub contents participate in the same identity.
	stub "$tmp/frameworks/Fixture.framework/Fixture.tbd" /Fixture.framework/Fixture _fixtureValue
	warm -F"$tmp/frameworks" -framework Fixture
	stub "$tmp/frameworks/Fixture.framework/Fixture.tbd" /Fixture.framework/Fixture _differentValue
	reject_changed -F"$tmp/frameworks" -framework Fixture
	# Binary dylibs and archives must track bytes rather than just their names.
	for kind in dylib a; do
		for symbol in fixtureValue differentValue; do
			printf '.text\n.globl _%s\n_%s: mov x0, #7\n ret\n' "$symbol" "$symbol" > "$tmp/binary.s"
			clang -target arm64-apple-macos11 -c "$tmp/binary.s" -o "$tmp/binary.o"
			if [ "$kind" = dylib ]; then
				clang -target arm64-apple-macos11 -dynamiclib "$tmp/binary.o" -Wl,-install_name,@rpath/libbinary.dylib -o "$tmp/second/libbinary.dylib"
			else
				rm -f "$tmp/second/libbinary.a"
				ar rcs "$tmp/second/libbinary.a" "$tmp/binary.o"
			fi
			if [ "$symbol" = fixtureValue ]; then warm -L"$tmp/second" -lbinary
			else reject_changed -L"$tmp/second" -lbinary; fi
		done
		rm -f "$tmp/second/libbinary.$kind"
	done
	if [ "$mode" = external ]; then
		# Apple ld treats -lname.o as an exact object filename.
		for value in 7 8; do
			printf '.text\n.globl _fixtureValue\n_fixtureValue: mov x0, #%s\n ret\n' "$value" > "$tmp/object.s"
			clang -target arm64-apple-macos11 -c "$tmp/object.s" -o "$tmp/second/fixture.o"
			if [ "$value" = 7 ]; then warm -L"$tmp/second" -lfixture.o
			else
				build -L"$tmp/second" -lfixture.o || fail 'changed exact object failed to link'
				if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'changed exact object reused an artifact'; fi
			fi
		done
		# The parent component follows the symlink before resolving libs.
		# Lexically cleaning this path would fingerprint the wrong directory.
		mkdir -p "$tmp/alias" "$tmp/remote/sub" "$tmp/remote/libs"
		ln -s ../remote/sub "$tmp/alias/jump"
		ar rcs "$tmp/remote/libs/libsymlinkfixture.a" "$tmp/second/fixture.o"
		for attempt in 1 2; do
			build -L"$tmp/alias/jump/../libs" -lsymlinkfixture || fail 'symlink parent path failed to link'
			if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'symlink parent path reused an artifact'; fi
		done
		# An unmodelled native option stays available to Apple ld. Repeated
		# builds bypass artifact reuse without treating our output as foreign.
		for attempt in 1 2; do
			build -L"$tmp/second" -lfixture -Wl,-headerpad,4096 || fail 'external native option was rejected'
			if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'unmodelled native option reused an artifact'; fi
		done
		printf 'long long nativeProbe(void) { return 3; }\n' > "$tmp/source/native.c"
		cat > "$tmp/source/main.meh" <<'MEH'
extern fn fixtureValue() int64
extern fn nativeProbe() int64
@impl c nativeProbe "native.c"
fn main() int64 { ret fixtureValue() + nativeProbe() }
MEH
		# The C producer recomputes its object to check actual headers and SDK
		# inputs. An identical object can reuse the linked image.
		warm -L"$tmp/second" -lfixture
		grep -Fq -- ' -x c -c ' "$tmp/build.log" || fail 'warm native build skipped checking the C object'
		printf 'long long nativeProbe(void) { return 4; }\n' > "$tmp/source/native.c"
		build -L"$tmp/second" -lfixture || fail 'changed native-source build failed'
		if grep -Fq "BUILD $tmp/app-$mode: up to date (cached)" "$tmp/build.log"; then fail 'changed C object reused an artifact'; fi
	fi
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Darwin provider cache: stubs, candidate precedence, reexports, frameworks, binaries and archives passed (%s)\n' "$modes"
