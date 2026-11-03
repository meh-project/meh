#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?compiler path required}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-darwin-direct-link.XXXXXX)
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'Darwin direct-link artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$root/tests/toolchain/darwin_link_check.go" >> "$tmp/frozen.sha256"
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1; fi
}
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
sdk_version=$(/usr/bin/xcrun --sdk macosx --show-sdk-version)
mkdir "$tmp/SDK with spaces" "$tmp/tool paths"
ln -s "$sdk/usr" "$tmp/SDK with spaces/usr"
ln -s "$sdk/System" "$tmp/SDK with spaces/System"
cp "$sdk/SDKSettings.json" "$tmp/SDK with spaces/SDKSettings.json"
run env CGO_ENABLED=0 "$limit" -k 5 60 go build -o "$tmp/check" "$root/tests/toolchain/darwin_link_check.go"
cat > "$tmp/tool paths/selected tool" <<'SH'
#!/bin/sh
printf '%s\0' "$@" > "$MEH_DARWIN_ARGUMENT_LOG"
exec /usr/bin/ld "$@"
SH
chmod +x "$tmp/tool paths/selected tool"
export MEH_DARWIN_ARGUMENT_LOG="$tmp/arguments"
export MEH_CACHE_DIR="$tmp/cache"
build() {
	run env MEH_BACKEND= "$limit" -k 5 45 "$compiler" build "$tmp/$kind" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/tool paths/selected tool" --sysroot "$tmp/SDK with spaces" --macos-version "$minimum" -o "$output" "$@"
}
for kind in exe dylib; do
	mkdir "$tmp/$kind"
	printf '@inc mehk\nfn targets()\n{\n p = mehk.Project("example.com/directlink")\n' > "$tmp/$kind/mehkfile"
	if [[ $kind == exe ]]; then
		printf ' target = p.Binary("probe")\n' >> "$tmp/$kind/mehkfile"
		printf 'fn main() int64 { ret 0 }\n' > "$tmp/$kind/main.meh"
		output="$tmp/probe"
	else
		printf ' target = p.SharedLibrary("probe")\n' >> "$tmp/$kind/mehkfile"
		printf '@mod probe\nfn Value() int64 { ret 7 }\n' > "$tmp/$kind/main.meh"
		output="$tmp/libprobe.dylib"
	fi
	cat >> "$tmp/$kind/mehkfile" <<'MEH'
 target.Source("main.meh")
 target.LinkFlags("release", "-Wl,-rpath,@loader_path/forwarded -Xlinker -rpath -Xlinker @loader_path/separate -rpath '@loader_path/direct space' -framework Foundation")
 target.LinkFlags("driver-error", "-fPIC")
 target.LinkFlags("native-error", "-Wl,-meh_unknown_native_option")
 target.LinkFlags("quote-error", "-rpath 'unfinished")
 mehk.AddProject(p)
}
MEH
	minimum=15.0
	build
	"$tmp/check" "$output" "$tmp/arguments" "$tmp/SDK with spaces" "$minimum" "$sdk_version" "$kind"
	if [[ $kind == exe ]]; then "$output"; fi
	rm "$tmp/arguments"
	build
	[[ ! -e $tmp/arguments ]] || { cat "$tmp/command.log" >&2; exit 1; }
	# SDK metadata and deployment changes must invalidate an otherwise warm build.
	"$tmp/check" sdk-version "$tmp/SDK with spaces/SDKSettings.json" 26.1
	build
	"$tmp/check" "$output" "$tmp/arguments" "$tmp/SDK with spaces" "$minimum" 26.1 "$kind"
	minimum=15.1
	build
	"$tmp/check" "$output" "$tmp/arguments" "$tmp/SDK with spaces" "$minimum" 26.1 "$kind"
	cp "$sdk/SDKSettings.json" "$tmp/SDK with spaces/SDKSettings.json"
	for profile in driver-error native-error quote-error; do
		if env MEH_BACKEND= "$limit" -k 5 45 "$compiler" build "$tmp/$kind" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --strip never --linker "$tmp/tool paths/selected tool" --profile "$profile" -o "$tmp/rejected-$kind-$profile" > "$tmp/error.log" 2>&1; then cat "$tmp/error.log" >&2; exit 1; fi
		case $profile in
			driver-error) grep -q 'compiler-driver option.*-fPIC.*incompatible' "$tmp/error.log" ;;
			native-error) grep -q 'unknown.*meh_unknown_native_option' "$tmp/error.log" ;;
			quote-error) grep -q 'unterminated quote in linker flags' "$tmp/error.log" ;;
		esac
		[[ ! -e $tmp/rejected-$kind-$profile ]]
	done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Darwin direct linking: executable/dylib metadata, SDK/deployment caches, ordered forwarding, quoted paths and explicit errors passed\n'
