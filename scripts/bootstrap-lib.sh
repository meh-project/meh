# Resolve the external frozen toolchain relative to a compiler checkout.
meh_bootstrap_root() (
	set -eu
	checkout=$1
	bootstrap=${MEH_BOOTSTRAP_ROOT:-$checkout/../meh-bootstrap}
	[ -f "$bootstrap/start.sh" ] && [ -d "$bootstrap/v0" ] || {
		echo "error: bootstrap checkout missing: $bootstrap; set MEH_BOOTSTRAP_ROOT" >&2
		exit 1
	}
	CDPATH= cd -- "$bootstrap"
	pwd -P
)

# Package tracked bootstrap sources, excluding generated executables and caches.
meh_bootstrap_archive() (
	set -eu
	bootstrap=$(meh_bootstrap_root "$1")
	git -C "$bootstrap" archive --format=tar HEAD
)

# Frozen C++ seeds embed libraries implicitly; self-hosted compilers need flags.
# Frozen v4 on ARM64 can build the full runtime from the live checkout.
# Using the automatic runtime for this first build can crash the seed.
meh_compiler_build_args() (
	set -eu
	case $("$1" --version) in
	meh\ *) ;;
	*) printf '%s ' '--runtime full --static-runtime --static-stdlib' ;;
	esac
	case $(uname -s) in
	Darwin) printf '%s ' '--macos-version 15.0' ;;
	Linux)
		cc=${CC:-${MEH_LLVM_PREFIX:+$MEH_LLVM_PREFIX/bin/clang}}
		target=$("${cc:-clang}" -dumpmachine 2>/dev/null) || target=
		# A frozen seed may default to the GNU interpreter on a musl host.
		case "$target" in *-linux-musl*) printf '%s ' "--target $target --sysroot /" ;; esac
		;;
	esac
)
