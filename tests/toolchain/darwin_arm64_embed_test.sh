#!/bin/sh
set -eu

compiler=${1:?usage: darwin_arm64_embed_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_embed_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_embed_test: compiler, stdlib and timeout are required' >&2
	exit 1
}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-darwin-arm64-embed.XXXXXX")
cleanup() { rc=$?; if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Embedded-asset artefacts: $tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "darwin_arm64_embed_test: $*" >&2
	exit 1
}

# Run only cache dependencies when checking this boundary during the audit.
if [ "${MEH_EMBED_CACHE_ONLY:-0}" = 1 ]; then
	for backend in ${MEH_EMBED_CACHE_BACKENDS:-native llvm}; do
		work="$tmp/cache-$backend"
		mkdir -p "$work/assets"
		cat > "$work/main.meh" <<'MEH'
@embed dir "assets" "assets"
@inc embed
fn main()
{
	names, e = embed.Readdir("assets")
	if e != nil { exit(1) }
	for name = names
	{
		value, e = embed.Readfile("assets/" + name)
		if e != nil { exit(2) }
		println("{}={}", name, value)
	}
}
MEH
		printf 'asset-A' > "$work/assets/payload.txt"
		for phase in first warm edit rename add remove; do
			case "$phase" in
				first|warm) printf 'payload.txt=asset-A\n' > "$work/expected" ;;
				edit)
					printf 'asset-B' > "$work/assets/payload.txt"
					printf 'payload.txt=asset-B\n' > "$work/expected" ;;
				rename)
					mv "$work/assets/payload.txt" "$work/assets/renamed.txt"
					printf 'renamed.txt=asset-B\n' > "$work/expected" ;;
				add)
					: > "$work/assets/empty.txt"
					printf 'empty.txt=\nrenamed.txt=asset-B\n' > "$work/expected" ;;
				remove)
					rm "$work/assets/empty.txt"
					printf 'renamed.txt=asset-B\n' > "$work/expected" ;;
			esac
			selection=; linker=--linker=mld
			if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
			if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" \
				"$timeout" -k 5 90 "$compiler" build "$work/main.meh" -o "$work/program" \
				--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker \
				> "$work/$phase.log" 2>&1; then
				cat "$work/$phase.log" >&2; fail "$backend $phase cache build failed"
			fi
			if [ "$phase" = warm ]; then
				grep -Fq "BUILD $work/program: up to date (cached)" "$work/$phase.log" || fail 'unchanged assets missed the cache'
			elif grep -Fq "BUILD $work/program: up to date (cached)" "$work/$phase.log"; then
				fail "$backend $phase reused stale embedded assets"
			fi
			"$timeout" -k 2 10 "$work/program" > "$work/actual" 2> "$work/stderr" || fail "$backend $phase execution failed"
			cmp "$work/expected" "$work/actual" || fail "$backend $phase embedded output differs"
			[ ! -s "$work/stderr" ] || fail "$backend $phase wrote unexpected diagnostics"
		done
		printf 'Embedded cache dependencies: %s passed (six build phases)\n' "$backend"
	done
	exit 0
fi

printf 'embedded asset initialization payload\n' > "$tmp/payload.bin"
printf 'native asset init ok\n' > "$tmp/expected.stdout"
: > "$tmp/expected.stderr"
backends='darwin-arm64'
policies=full
runtime_leak=${MEH_LEAK:-0}
if [ "${MEH_EMBED_LEAK_ONLY:-0}" = 1 ]; then
	policies='full leak'
	runtime_leak=1
	find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
	shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
fi

for codec in plain gzip; do
	work="$tmp/$codec"
	mkdir -p "$work"
	cp "$tmp/payload.bin" "$work/payload.bin"
	if [ "$codec" = gzip ]; then printf '%s\n' '@embed compression "gzip"' > "$work/main.meh"; else : > "$work/main.meh"; fi
	cat >> "$work/main.meh" <<'MEH'
@embed "payload.bin"
@inc embed
class EmbeddedCycle { next:EmbeddedCycle }
fn main()
{
	if len(argv) == 0 or argv[0] != "unread"
	{
		contents, e = embed.Readfile("payload.bin")
		if e != nil or contents != "embedded asset initialization payload\n" { exit(1) }
	}
	if len(argv) > 0 and argv[0] == "leak"
	{
		value = new EmbeddedCycle
		value.next = value
	}
	println("native asset init ok")
}
MEH
	for policy in $policies; do
		for backend in $backends; do
			binary="$work/$backend-$policy"
			command=build
			set -- --runtime full
			if [ "$policy" = leak ]; then command=run; set -- --leakcheck --quiet; fi
			if [ "${MEH_EMBED_LEAK_ONLY:-0}" = 1 ]; then
				if [ "$backend" = llvm ]; then
					if [ -n "${MEH_TEST_LLVM_LINKER:-}" ]; then set -- "$@" --linker "$MEH_TEST_LLVM_LINKER"; fi
				else set -- "$@" --linker mld
				fi
			fi
			if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$work/cache-$backend" \
				"$timeout" -k 5 90 "$compiler" "$command" "$work/main.meh" -o "$binary" \
				--stdlib "$stdlib" "$@" --static-runtime --static-stdlib --force \
				> "$binary.build.log" 2>&1; then
				cat "$binary.build.log" >&2
				fail "$backend could not build $codec embedded-asset fixture"
			fi
			for mode in read unread; do
				if [ "${MEH_EMBED_LEAK_ONLY:-0}" = 1 ]; then
					printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
				fi
				if ! MEH_LEAK="$runtime_leak" "$timeout" -k 2 10 "$binary" "$mode" > "$binary.$mode.stdout" 2> "$binary.$mode.stderr"; then
					cat "$binary.$mode.stdout" "$binary.$mode.stderr" >&2
					fail "$backend $codec $policy $mode fixture failed"
				fi
				cmp "$tmp/expected.stdout" "$binary.$mode.stdout" || fail "$backend $codec stdout differs"
				cmp "$tmp/expected.stderr" "$binary.$mode.stderr" || fail "$backend $codec $policy $mode stderr differs"
			done
			if [ "${MEH_EMBED_LEAK_ONLY:-0}" = 1 ]; then
				MEH_LEAK=1 "$timeout" -k 2 10 "$binary" leak > "$binary.leak.stdout" 2> "$binary.leak.stderr" || fail 'cycle control failed'
				cmp "$tmp/expected.stdout" "$binary.leak.stdout" || fail 'cycle control stdout differs'
				grep -Eq '^meh leak report: 1 object\(s\) never freed ' "$binary.leak.stderr" || fail 'asset shutdown must retain real cycle reporting'
			fi
		done
	done
done
if [ "${MEH_EMBED_LEAK_ONLY:-0}" = 1 ]; then
	shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
	echo 'Embedded-asset shutdown: native/LLVM plain/gzip, full/leak and read/unread pass'
	exit 0
fi

# The default hosted startup path calls only runtimeStartupBase for embedded
# files. Verify registration of empty and binary data from several mappings.
work="$tmp/default-multiple"
mkdir -p "$work/assets/data"
: > "$work/assets/empty.bin"
printf '\000\001\177\200\377' > "$work/assets/data/binary.bin"
printf 'second embedded file\n' > "$work/message.txt"
cat > "$work/main.meh" <<'MEH'
@embed file "assets/empty.bin" "assets/empty.bin"
@embed file "assets/data/binary.bin" "assets/data/binary.bin"
@embed "assets/message.txt" "message.txt"
@inc embed
@inc io
@inc os
fn main()
{
	empty, e = embed.ReadfileBytes("assets/empty.bin")
	if e != nil or len(empty) != 0 { exit(1) }
	binary, e = embed.ReadfileBytes("assets/data/binary.bin")
	if e != nil or len(binary) != 5 or binary[0] != 0 or binary[1] != 1 or binary[2] != 127 or binary[3] != 128 or binary[4] != 255 { exit(2) }
	message, e = embed.Readfile("assets/message.txt")
	if e != nil or message != "second embedded file\n" { exit(3) }
	entries, e = embed.Readdir("assets")
	if e != nil or len(entries) != 3 or entries[0] != "data" or entries[1] != "empty.bin" or entries[2] != "message.txt" { exit(4) }
	if !embed.Isdir("assets/data") or !embed.Exists("assets/data/binary.bin") { exit(5) }
	// Explicit embed.Open and embed.Overlay succeed, while os.Open must NOT fall back to embedded assets.
	ef, ee = embed.Open("assets/message.txt")
	if ee != nil { exit(6) }
	readAll, re = io.ReadAll(ef)
	_ = ef.close()
	if re != nil or readAll != "second embedded file\n" { exit(7) }
	ov = embed.Overlay(".")
	if ov.Source("assets/message.txt") != "embedded" { exit(8) }
	ovText, ove = ov.ReadFile("assets/message.txt")
	if ove != nil or ovText != "second embedded file\n" { exit(9) }
	_, hostErr = os.Open("assets/message.txt", "r")
	if hostErr == nil { exit(10) }
	println("native asset init ok")
}
MEH
printf 'native asset init ok\n' > "$tmp/expected.stdout"
for backend in $backends; do
	work_backend="$work/$backend"
	mkdir -p "$work_backend"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$work_backend/cache" \
		"$timeout" -k 5 90 "$compiler" build "$work/main.meh" -o "$work_backend/program" \
		--stdlib "$stdlib" --runtime auto --static-runtime --static-stdlib --force \
		> "$work_backend/build.log" 2>&1; then
		cat "$work_backend/build.log" >&2
		fail "$backend could not build default-runtime empty/binary/multiple-asset fixture"
	fi
	set +e
	"$timeout" -k 2 10 "$work_backend/program" > "$work_backend/stdout" 2> "$work_backend/stderr"
	rc=$?
	set -e
	[ "$rc" -eq 0 ] || { cat "$work_backend/stdout" "$work_backend/stderr" >&2; fail "$backend default-runtime assets exited $rc"; }
	cmp "$tmp/expected.stdout" "$work_backend/stdout" || fail "$backend default-runtime asset stdout differs"
	cmp "$tmp/expected.stderr" "$work_backend/stderr" || fail "$backend default-runtime asset stderr differs"
done
cmp "$work/darwin-arm64/stdout" "$work/llvm/stdout" || fail 'default-runtime asset stdout differs between backends'
cmp "$work/darwin-arm64/stderr" "$work/llvm/stderr" || fail 'default-runtime asset stderr differs between backends'

# The script library C host explicitly invokes the generated initializer before
# calling an exported function, matching the existing mehscript host contract.
mkdir -p "$tmp/library"
cp "$tmp/payload.bin" "$tmp/library/payload.bin"
cat > "$tmp/library/exports.meh" <<'MEH'
@mod embedprobe
@embed "payload.bin"
@inc embed
fn ReadAsset() bool
{
	contents, e = embed.Readfile("payload.bin")
	ret e == nil and contents == "embedded asset initialization payload\n"
}
MEH
cat > "$tmp/library-consumer.c" <<'C'
#include "asset.h"
extern void meh_library_init(void) __asm__("_meh.library.init");
int main(void)
{
	meh_library_init();
	return asset_readAsset() ? 0 : 1;
}
C
for backend in $backends; do
	work="$tmp/library-$backend"
	mkdir -p "$work"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$work/cache" \
		"$timeout" -k 5 90 "$compiler" build "$tmp/library/exports.meh" \
		-o "$work/libasset.a" --stdlib "$stdlib" --static-runtime --static-stdlib --force \
		> "$work/build.log" 2>&1; then
		cat "$work/build.log" >&2
		fail "$backend could not build asset-bearing static library"
	fi
	"$timeout" -k 5 30 clang -I"$work" "$tmp/library-consumer.c" "$work/libasset.a" \
		-o "$work/consumer" > "$work/link.log" 2>&1 || { cat "$work/link.log" >&2; fail "$backend asset library consumer did not link"; }
	"$timeout" -k 2 10 "$work/consumer" > "$work/stdout" 2> "$work/stderr" || {
		cat "$work/stdout" "$work/stderr" >&2
		fail "$backend asset library initializer/consumer failed"
	}
	[ ! -s "$work/stdout" ] && [ ! -s "$work/stderr" ] || fail "$backend asset library consumer wrote unexpected output"
done

# Shared-library consumers use the same explicit init protocol. Exercise a
# dynamic consumer as well as the static archive above.
mkdir -p "$tmp/shared-library"
cp "$tmp/payload.bin" "$tmp/shared-library/payload.bin"
cat > "$tmp/shared-library/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/embed/shared-asset")
	l = p.SharedLibrary("asset")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
cat > "$tmp/shared-library/exports.meh" <<'MEH'
@mod embedprobe
@embed "payload.bin"
@inc embed
fn ReadAsset() bool
{
	contents, e = embed.Readfile("payload.bin")
	ret e == nil and contents == "embedded asset initialization payload\n"
}
MEH
for backend in $backends; do
	work="$tmp/shared-library-$backend"
	mkdir -p "$work"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$work/cache" \
		"$timeout" -k 5 90 "$compiler" build "$tmp/shared-library" \
		-o "$work/libasset.dylib" --stdlib "$stdlib" --static-runtime --static-stdlib --force \
		> "$work/build.log" 2>&1; then
		cat "$work/build.log" >&2
		fail "$backend could not build asset-bearing shared library"
	fi
	"$timeout" -k 5 30 clang -I"$work" "$tmp/library-consumer.c" "$work/libasset.dylib" \
		-Wl,-rpath,"$work" -o "$work/consumer" > "$work/link.log" 2>&1 || { cat "$work/link.log" >&2; fail "$backend asset shared-library consumer did not link"; }
	"$timeout" -k 2 10 "$work/consumer" > "$work/stdout" 2> "$work/stderr" || {
		cat "$work/stdout" "$work/stderr" >&2
		fail "$backend asset shared-library initializer/consumer failed"
	}
	[ ! -s "$work/stdout" ] && [ ! -s "$work/stderr" ] || fail "$backend asset shared-library consumer wrote unexpected output"
done
echo 'darwin_arm64_embed_test: executable and library asset registration pass for plain/gzip, empty and binary assets'
