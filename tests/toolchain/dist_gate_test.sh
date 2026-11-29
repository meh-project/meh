#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
fixture=$tmp/repository
mkdir -p "$fixture/scripts" "$fixture/tests/memory" "$fixture/stdlib/test" "$fixture/docs" "$fixture/mehc" "$tmp/bin"
cp "$root"/scripts/dist-*.sh "$root/scripts/selfhost-lib.sh" "$root/scripts/normalise-macho.pl" "$root/scripts/uninstall-meh.sh" "$fixture/scripts/"
cp -R "$root/scripts/pkg" "$fixture/scripts/"
printf '# test\n' >"$fixture/README.md"
cp "$root/docs/README.md" "$root/docs/getting-started.md" "$root/docs/installation.md" "$fixture/docs/"
# Extracted documentation must not leak into the release even if present locally.
printf '# excluded\n' >"$fixture/docs/spec.md"
cat >"$fixture/tests/memory/run.sh" <<'STUB'
#!/bin/sh
echo memory >>"$TEST_LOG"
STUB
chmod +x "$fixture/tests/memory/run.sh"
cat >"$tmp/compiler" <<'STUB'
#!/bin/sh
set -eu
command=$1
shift
if [ "$command" = version ]; then echo 'mehc (test)'; exit; fi
printf '%s %s\n' "$command" "$*" >>"$TEST_LOG"
output=
prefix=
source=$1
while [ "$#" -gt 0 ]; do
	case $1 in
	-o) output=$2; shift ;;
	--prefix=*) prefix=${1#--prefix=} ;;
	--prefix) prefix=$2; shift ;;
	esac
	shift
done
case $command in
build)
	mkdir -p "$(dirname "$output")"
	case $output in
	*/app) printf '#!/bin/sh\necho 42\n' >"$output" ;;
	*) cp "$TEST_COMPILER" "$output" ;;
	esac
	chmod +x "$output"
	;;
install)
	mkdir -p "$prefix/bin"
	if [ "$source" = "$TEST_FIXTURE/mehc" ]; then
		cp "$output" "$prefix/bin/mehc"
		mkdir -p "$prefix/stdlib"
		if [ "${TEST_CORRUPT:-}" = stage ]; then echo '# corrupted stage' >>"$prefix/bin/mehc"; fi
	else
		cp "$TEST_COMPILER" "$prefix/bin/smoke"
	fi
	;;
package) echo 'smoke archive' >"$output" ;;
shape) if [ "$source" = -p ]; then cat; fi ;;
check) ;;
*) exit 1 ;;
esac
STUB
cat >"$tmp/bin/pkgbuild" <<'STUB'
#!/bin/sh
set -eu
payload=
while [ "$#" -gt 0 ]; do
	if [ "$1" = --root ]; then payload=$2; shift; fi
	output=$1
	shift
done
mkdir -p "$output/Payload"
if [ -n "$payload" ]; then cp -R "$payload/." "$output/Payload/"; fi
STUB
cat >"$tmp/bin/productbuild" <<'STUB'
#!/bin/sh
set -eu
while [ "$#" -gt 0 ]; do
	if [ "$1" = --package-path ]; then stage=$2; shift; fi
	output=$1
	shift
done
tar -czf "$output" -C "$stage" meh-payload.pkg replace-existing.pkg
STUB
cat >"$tmp/bin/pkgutil" <<'STUB'
#!/bin/sh
set -eu
echo "pkgutil $1" >>"$TEST_LOG"
if [ "$1" = --expand-full ]; then
	mkdir "$3"
	tar -xzf "$2" -C "$3"
	if [ "${TEST_CORRUPT:-}" = pkg ]; then echo '# corrupted payload' >>"$3/meh-payload.pkg/Payload/bin/mehc"; fi
fi
STUB
cat >"$tmp/bin/productsign" <<'STUB'
#!/bin/sh
set -eu
echo productsign >>"$TEST_LOG"
cp "$3" "$4"
STUB
cat >"$tmp/bin/codesign" <<'STUB'
#!/bin/sh
set -eu
echo "codesign $*" >>"$TEST_LOG"
if [ "${TEST_SIGNATURE_FAIL:-0}" = 1 ] && [ "$1" = --verify ]; then exit 8; fi
if [ "${TEST_CORRUPT:-}" = tar ] && [ "$1" = --options ]; then
	for binary do :; done
	echo '# corrupted signature content' >>"$binary"
fi
STUB
cat >"$tmp/bin/xcrun" <<'STUB'
#!/bin/sh
echo "xcrun $1 $2" >>"$TEST_LOG"
STUB
cat >"$tmp/bin/spctl" <<'STUB'
#!/bin/sh
echo spctl >>"$TEST_LOG"
STUB
cat >"$tmp/bin/uname" <<'STUB'
#!/bin/sh
case $1 in -s) echo Darwin ;; -m) echo arm64 ;; *) exit 1 ;; esac
STUB
chmod +x "$tmp/compiler" "$tmp/bin/"*
export TEST_COMPILER=$tmp/compiler TEST_FIXTURE=$fixture TEST_LOG=$tmp/invocations
export PATH="$tmp/bin:$PATH" MEHC=$tmp/compiler
export MEH_SIGNING_IDENTITY='Test Application' MEH_INSTALLER_IDENTITY='Test Installer'
export MEH_APPLE_ID=test MEH_TEAM_ID=test MEH_APP_PASSWORD=test
export BUILD_DIR=$tmp/build STAGE_DIR=$tmp/stage TARBALL_OUTPUT=$tmp/compiler.tgz PKG_OUTPUT=$tmp/compiler.pkg
"$fixture/scripts/dist-signed-darwin.sh" >"$tmp/result" 2>&1 || { cat "$tmp/result"; exit 1; }
[ "$(grep -c "^build $fixture/mehc/ " "$TEST_LOG")" = 3 ]
[ "$(grep -c '^memory$' "$TEST_LOG")" = 1 ]
[ ! -e "$STAGE_DIR/usr/local/meh/bin/mehshape" ]
[ -x "$STAGE_DIR/usr/local/meh/bin/mob" ]
for document in README.md getting-started.md installation.md; do
	cmp "$root/docs/$document" "$STAGE_DIR/usr/local/meh/docs/$document"
done
[ ! -e "$STAGE_DIR/usr/local/meh/docs/spec.md" ]
grep -Fq "build $fixture/tools/mob/main.meh " "$TEST_LOG"
grep -Fqx "codesign --options runtime --force --sign Test Application $STAGE_DIR/usr/local/meh/bin/mob" "$TEST_LOG"
tar -tzf "$TARBALL_OUTPUT" | grep -qx './usr/local/meh/bin/mob'
mkdir "$tmp/pkg-content"
tar -xzf "$PKG_OUTPUT" -C "$tmp/pkg-content"
[ -x "$tmp/pkg-content/meh-payload.pkg/Payload/bin/mob" ]

for operation in productsign spctl 'pkgutil --check-signature' 'xcrun notarytool submit' 'xcrun stapler staple' 'xcrun stapler validate'; do
	grep -qx "$operation" "$TEST_LOG"
done
[ "$(grep -c '^codesign --verify --strict ' "$TEST_LOG")" = 6 ]
grep -Fqx "codesign --verify --strict $STAGE_DIR/usr/local/meh/bin/mehdoc" "$TEST_LOG"
for corruption in stage tar pkg; do
	if TEST_CORRUPT=$corruption "$fixture/scripts/dist-signed-darwin.sh" >"$tmp/$corruption.log" 2>&1; then
		echo "distribution gate accepted corrupted $corruption compiler" >&2; exit 1
	fi
	grep -q 'compiler content mismatch' "$tmp/$corruption.log"
done
if TEST_SIGNATURE_FAIL=1 "$fixture/scripts/dist-signed-darwin.sh" >"$tmp/signature.log" 2>&1; then
	echo 'distribution gate ignored signature failure' >&2; exit 1
fi
if MEH_SKIP_SIGNING=1 "$fixture/scripts/dist-signed-darwin.sh" >"$tmp/skip.log" 2>&1; then exit 1; fi
# Standalone commands must each run their own three-build gate and memory suite.
for script in dist-tarball dist-pkg; do
	: >"$TEST_LOG"
	"$fixture/scripts/$script.sh" >"$tmp/standalone.log" 2>&1 || { cat "$tmp/standalone.log"; exit 1; }
	[ "$(grep -c "^build $fixture/mehc/ " "$TEST_LOG")" = 3 ]
	[ "$(grep -c '^memory$' "$TEST_LOG")" = 1 ]
done
echo 'distribution gates: ok'
