#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
compiler=${1:?fresh compiler required}; stdlib=${2:?frozen standard library required}
xcode=/Applications/Xcode.app/Contents/Developer
clt=/Library/Developer/CommandLineTools
if [ ! -x "$xcode/Toolchains/XcodeDefault.xctoolchain/usr/bin/ld" ] || [ ! -x "$clt/usr/bin/ld" ]; then
	printf 'Apple launcher cache: requires Xcode and Command Line Tools\n'; exit 0
fi
tmp=$(mktemp -d /tmp/meh-apple-launcher-cache.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Apple launcher cache artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
unset TOOLCHAINS SDKROOT MEH_LEAK
sdk=$(DEVELOPER_DIR="$clt" /usr/bin/xcrun --sdk macosx --show-sdk-path)
for selection in "$xcode" "$clt"; do DEVELOPER_DIR="$selection" /usr/bin/xcrun --no-cache --find ld; done > "$tmp/delegates"
[ "$(sort -u "$tmp/delegates" | wc -l | tr -d ' ')" = 2 ]
mkdir "$tmp/source"
printf 'fn main() int64 { ret 17 }\n' > "$tmp/source/main.meh"
find "$tmp/source" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$0" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
linker=/usr/bin/ld
ln -s /usr/bin/ld "$tmp/oddname"
build() {
	DEVELOPER_DIR="$developer" MEH_BACKEND="$selection" CC=/__meh_unused_cc_missing__ CXX=/__meh_unused_cxx_missing__ MEH_CACHE_DIR="$tmp/cache-$backend" "$limit" -k 5 90 "$compiler" build "$tmp/source" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --sysroot "$sdk" --linker "$linker" -o "$output" > "$1" 2>&1
}
for backend in ${MEH_APPLE_LAUNCHER_BACKENDS:-native llvm}; do
	selection=; [ "$backend" = native ] || selection=llvm
	output="$tmp/program-$backend"
	for developer in "$xcode" "$clt"; do
		case "$developer" in "$xcode") label=xcode ;; *) label=clt ;; esac
		for pass in cold warm; do
			log="$tmp/$backend-$label-$pass.log"
			build "$log" || { cat "$log" >&2; exit 1; }
			status=0; "$output" || status=$?
			[ "$status" = 17 ]
			if [ "$pass" = cold ]; then
				grep -Fq "$tmp/source/main.meh -> $output: compiling" "$log" || { cat "$log" >&2; printf 'changed Apple launcher delegate reused an earlier image\n' >&2; exit 1; }
			else
				grep -Fq "BUILD $output: up to date (cached)" "$log" || { cat "$log" >&2; exit 1; }
			fi
		done
	done
	shasum -a 256 "$output" > "$tmp/$backend-published.sha256"
	find "$tmp/cache-$backend" -name '*.entry' -type f -exec shasum -a 256 {} + >> "$tmp/$backend-published.sha256"
	developer="$tmp/missing-developer"
	if build "$tmp/$backend-failed-selection.log"; then printf 'invalid explicit Apple launcher selection succeeded\n' >&2; exit 1; fi
	grep -Fq 'could not resolve selected Apple linker launcher' "$tmp/$backend-failed-selection.log"
	shasum -a 256 -c "$tmp/$backend-published.sha256" > "$tmp/$backend-published.verify.log"
	if [ "$backend" = native ]; then
		developer="$xcode"; linker="$tmp/oddname"
		if build "$tmp/$backend-alias.log"; then printf 'renamed Apple shim lost its original dispatch behaviour\n' >&2; exit 1; fi
		grep -Fq "Failed to locate 'oddname'" "$tmp/$backend-alias.log"
		shasum -a 256 -c "$tmp/$backend-published.sha256" > "$tmp/$backend-alias.verify.log"
		linker=/usr/bin/ld
	fi
	printf 'Apple launcher cache: %s delegate selection, warm reuse and failure preservation passed\n' "$backend"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
