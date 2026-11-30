#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
. "$root/scripts/bootstrap-lib.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-bootstrap-paths.XXXXXX")
tmp=$(CDPATH= cd -- "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' 0 HUP INT TERM
fail() { echo "bootstrap_paths_test: $*" >&2; exit 1; }
mkdir -p "$tmp/meh/scripts" "$tmp/meh-bootstrap/v0" "$tmp/external bootstrap/v0"
for bootstrap in "$tmp/meh-bootstrap" "$tmp/external bootstrap"; do
	printf '#!/bin/sh\n' > "$bootstrap/start.sh"
	git -C "$bootstrap" init -q
	git -C "$bootstrap" add start.sh
	git -C "$bootstrap" -c user.name=Test -c user.email=test@example.invalid commit -qm 'Add frozen entry point'
	mkdir "$bootstrap/build"
	printf 'generated\n' > "$bootstrap/build/cache"
	printf 'executable\n' > "$bootstrap/mehc"
done
unset MEH_BOOTSTRAP_ROOT
[ "$(meh_bootstrap_root "$tmp/meh")" = "$tmp/meh-bootstrap" ] || fail 'sibling resolution failed'
MEH_BOOTSTRAP_ROOT="$tmp/external bootstrap"
export MEH_BOOTSTRAP_ROOT
[ "$(meh_bootstrap_root "$tmp/meh")" = "$MEH_BOOTSTRAP_ROOT" ] || fail 'override with spaces failed'
meh_bootstrap_archive "$tmp/meh" > "$tmp/bootstrap.tar"
[ "$(tar -tf "$tmp/bootstrap.tar")" = start.sh ] || fail 'archive included generated artefacts'
MEH_BOOTSTRAP_ROOT="$tmp/missing"
if meh_bootstrap_root "$tmp/meh" > "$tmp/output" 2>&1; then fail 'missing checkout accepted'; fi
grep -q 'set MEH_BOOTSTRAP_ROOT' "$tmp/output" || fail 'missing recovery message'
# Self-hosted bootstrap consumers must request the embedded full runtime.
printf '#!/bin/sh\necho "mehc (dev-dirty)"\n' > "$tmp/selfhost"
printf '#!/bin/sh\necho "meh dev-dirty"\n' > "$tmp/cpp"
chmod +x "$tmp/selfhost" "$tmp/cpp"
case $(meh_compiler_build_args "$tmp/selfhost") in
*'--runtime full --static-runtime --static-stdlib'*) ;;
*) fail 'self-hosted compiler did not select the embedded full runtime' ;;
esac
case $(meh_compiler_build_args "$tmp/cpp") in
*--static-*|*--runtime*) fail 'C++ seed received unsupported runtime flags' ;;
esac

mkdir -p "$tmp/live source/mehc/platform/host" "$tmp/live source/stdlib" "$tmp/frozen work"
printf '@mod mehc\n@inc ./platform/host\n' > "$tmp/live source/mehc/sources.meh"
touch "$tmp/live source/mehc/main.meh" "$tmp/live source/mehc/tool_darwin.meh" \
	"$tmp/live source/mehc/tool_windows.meh" "$tmp/live source/mehc/cache_windows_x86_64.meh" \
	"$tmp/live source/mehc/platform/host/tool_darwin.meh" "$tmp/live source/mehc/platform/host/tool_windows.meh"
cat > "$tmp/frozen seed" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then printf '%s\n' 'mehc (v0.78.0)'; exit; fi
[ "$1" = build ]
[ -f mehc/main.meh ] && [ -f mehc/tool_darwin.meh ]
[ ! -e mehc/tool_windows.meh ] && [ ! -e mehc/cache_windows_x86_64.meh ]
[ -f mehc/platform/host/tool_darwin.meh ] && [ ! -e mehc/platform/host/tool_windows.meh ]
case " $* " in *' --runtime full --static-runtime --static-stdlib '*) ;; *) exit 1;; esac
while [ "$1" != -o ]; do shift; done
printf 'temporary compiler\n' > "$2"
EOF
chmod +x "$tmp/frozen seed"
meh_build_seed_compiler "$tmp/frozen seed" "$tmp/live source" "$tmp/frozen work" \
	"$tmp/new compiler" || fail 'frozen seed source selection failed'
[ -f "$tmp/new compiler" ] || fail 'frozen seed did not receive the output path'
[ -f "$tmp/live source/mehc/tool_windows.meh" ] || fail 'frozen staging modified the checkout'

cat > "$tmp/current seed" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then printf '%s\n' 'mehc (dev-dirty)'; exit; fi
[ "$1" = build ]
while [ "$1" != -o ]; do shift; done
printf 'temporary compiler\n' > "$2"
EOF
chmod +x "$tmp/current seed"
MEH_STAGE1="$tmp/current seed" sh "$root/scripts/bootstrap.sh" --build-only "$tmp/build only"
[ -f "$tmp/build only" ] || fail 'build-only did not publish the requested compiler'

cat > "$tmp/handoff seed" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then printf '%s\n' 'mehc (v0.78.0)'; exit; fi
[ "$1" = build ]
[ ! -e mehc/platform/host/build_digest_windows.meh ]
while [ "$1" != -o ]; do shift; done
cat > "$2" <<'CURRENT'
#!/bin/sh
set -eu
[ "$PWD" = "$TEST_CHECKOUT" ]
[ "$#" -eq 4 ] && [ "$1" = build ] && [ "$2" = . ]
[ "$3" = --stdlib ] && [ "$4" = "$TEST_CHECKOUT/stdlib" ]
CURRENT
chmod +x "$2"
EOF
chmod +x "$tmp/handoff seed"
MEH_STAGE1="$tmp/handoff seed" TEST_CHECKOUT="$root" \
	sh "$root/scripts/bootstrap.sh" --build --stdlib "$root/stdlib" ||
	fail 'repository build did not hand off to the current compiler'

(
	uname() { printf '%s\n' Linux; }
	cat >"$tmp/clang" <<'EOF'
#!/bin/sh
[ "$1" = -dumpmachine ] || exit 1
printf '%s\n' "$TEST_BOOTSTRAP_TRIPLE"
EOF
	chmod +x "$tmp/clang"
	export CC="$tmp/clang" TEST_BOOTSTRAP_TRIPLE
	for arch in aarch64 x86_64; do
		TEST_BOOTSTRAP_TRIPLE="$arch-alpine-linux-musl"
		case $(meh_compiler_build_args "$tmp/selfhost") in
		*"--target $TEST_BOOTSTRAP_TRIPLE --sysroot /"*) ;;
		*) fail 'musl seed did not receive the native target and sysroot' ;;
		esac
	done
	TEST_BOOTSTRAP_TRIPLE=x86_64-unknown-linux-gnu
	case $(meh_compiler_build_args "$tmp/selfhost") in
	*--target*) fail 'GNU seed received a target override' ;;
	esac
)
# Compiler versioning must use its own repository, independently of bootstrap tags.
cp "$root/scripts/source-version.sh" "$tmp/meh/scripts/"
cp "$root/scripts/version.cmake" "$tmp/meh/scripts/version.cmake"
git -C "$tmp/meh" init -q
git -C "$tmp/meh" add scripts/version.cmake
git -C "$tmp/meh" -c user.name=Test -c user.email=test@example.invalid commit -qm 'Add version generator'
git -C "$tmp/meh" tag v1.2.3
git -C "$tmp/meh-bootstrap" tag v9.8.7
cmake "-DMEH_VERSION_OUTPUT=$tmp/version.h" -P "$tmp/meh/scripts/version.cmake"
grep -q 'MEH_VERSION "v1.2.3"' "$tmp/version.h" || fail 'compiler version used external metadata'
echo 'bootstrap_paths_test: ok'
