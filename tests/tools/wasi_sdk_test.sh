#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: wasi_sdk_test.sh COMPILER [--official]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
mode=${2:-local}
export TMPDIR=/tmp/meh-build
mkdir -p "$TMPDIR"
work=$(mktemp -d "$TMPDIR/meh-wasi-sdk.XXXXXX")
server=
cleanup()
{
	if [ -n "$server" ]; then
		kill "$server" 2>/dev/null || true
		wait "$server" 2>/dev/null || true
	fi
	rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export MEH_PLUGIN_DIR="$work/plugins"
set -- "$(uname -s)" "$(uname -m)"
case "$1" in
	Darwin)
		if [ "$2" = arm64 ] || [ "$(/usr/bin/sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then
			host=darwin-arm64
		else
			host=darwin-x86_64
		fi
		;;
	Linux)
		case "$2" in
			aarch64|arm64) host=linux-arm64 ;;
			x86_64|amd64) host=linux-x86_64 ;;
			*) host=linux-$2 ;;
		esac
		;;
	*) host=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')-$2 ;;
esac

id=toolchain.wasm32-wasi
sdk="$MEH_PLUGIN_DIR/$id@33.0"
case "$host" in
	darwin-arm64|darwin-x86_64|linux-arm64|linux-x86_64) ;;
	*)
		if "$compiler" tool install "$id" > "$work/error" 2>&1; then exit 1; fi
		grep -F "unsupported host '$host'" "$work/error"
		test ! -e "$MEH_PLUGIN_DIR"
		exit
		;;
esac

verify_manifest()
{
	grep -Fq "\"host\":\"$host\"" "$sdk/manifest.json"
	grep -Fq "\"sha256\":\"$1\"" "$sdk/manifest.json"
}

if [ "$mode" = --official ]; then
	case "$host" in
		darwin-arm64)
			digest=85c997a2665ead91673b5bb88b7d0df3fc8900df3bfa244f720d478187bbdc78
			time_flag=-l ;;
		darwin-x86_64)
			digest=18f3f201ba9734e6a4455b0b6410690395a55e9ffa9f6f5066f66083a94b93b3
			time_flag=-l ;;
		linux-arm64)
			digest=4f98ee738c7abb45c81a94d1461fc53cc569d1cd01498951c8184d841a027844
			time_flag=-v ;;
		linux-x86_64)
			digest=0ba8b5bfaeb2adf3f29bab5841d76cf5318ab8e1642ea195f88baba1abd47bce
			time_flag=-v ;;
	esac
	/usr/bin/time "$time_flag" "$compiler" tool install "$id"
	verify_manifest "$digest"
	"$sdk/bin/clang" --version
	"$sdk/bin/wasm-ld" --version
	printf '#include <stdio.h>\nint main(void) { return puts("WASI") < 0; }\n' > "$work/probe.c"
	"$sdk/bin/clang" --sysroot="$sdk/share/wasi-sysroot" "$work/probe.c" -o "$work/probe.wasm"
	test "$(od -An -tx1 -N8 "$work/probe.wasm" | tr -d ' \n')" = 0061736d01000000
	exit
fi
test "$mode" = local

export MEH_CACHE_DIR="$work/cache"
"$compiler" build "$root/tests/meh-test" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$work/meh-test"
mkdir -p "$work/www" "$work/source/sdk/bin" "$work/source/sdk/share/wasi-sysroot"
printf '#!/bin/sh\nexit 0\n' > "$work/source/sdk/bin/clang"
chmod +x "$work/source/sdk/bin/clang"
ln -s clang "$work/source/sdk/bin/wasm-ld"
dd if=/dev/urandom of="$work/source/sdk/large" bs=1048576 count=65 2>/dev/null
tar -czf "$work/www/sdk.tgz" -C "$work/source" sdk
test "$(wc -c < "$work/www/sdk.tgz")" -gt 67108864
rm "$work/source/sdk/large"
rm "$work/source/sdk/bin/wasm-ld"
tar -czf "$work/www/incomplete.tgz" -C "$work/source" sdk
printf 'not a tar archive\n' > "$work/www/invalid.tgz"

checksum()
{
	if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"
	else shasum -a 256 "$1"
	fi | awk '{print $1}'
}
port=$((20000 + $$ % 20000))
"$work/meh-test" static-server "$work/www" "$port" &
server=$!
sleep 1
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
base="http://127.0.0.1:$port"
digest=$(checksum "$work/www/sdk.tgz")
"$compiler" tool list | grep -F "$id"
"$compiler" tool install "$id" --url "$base/sdk.tgz" --sha256 "$digest"
verify_manifest "$digest"
test -x "$sdk/bin/clang" && test -x "$sdk/bin/wasm-ld"
test "$(wc -c < "$sdk/large")" -eq 68157440
touch "$sdk/old-install"

reject()
{
	file=$1
	sha=$2
	message=$3
	if "$compiler" tool install "$id" --reinstall --url "$base/$file" --sha256 "$sha" > "$work/error" 2>&1; then
		echo "WASI reinstall unexpectedly accepted $file" >&2
		exit 1
	fi
	grep -F "$message" "$work/error"
	test -f "$sdk/old-install"
	verify_manifest "$digest"
	test -z "$(find "$MEH_PLUGIN_DIR" -name '.meh-plugin-*' -print)"
}

reject invalid.tgz "$digest" 'sha256 mismatch'
reject invalid.tgz "$(checksum "$work/www/invalid.tgz")" 'could not extract tool archive'
reject incomplete.tgz "$(checksum "$work/www/incomplete.tgz")" 'incomplete WASI SDK'
"$compiler" tool install "$id" --reinstall --url "$base/sdk.tgz" --sha256 "$digest"
test ! -e "$sdk/old-install"
verify_manifest "$digest"
