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

# Build the live compiler with a frozen seed, keeping compatibility inputs
# in the caller's temporary workspace.
meh_build_seed_compiler() (
	set -eu
	seed=$1
	checkout=$2
	work=$3
	output=$4
	shift 4
	source_root=$checkout
	case $("$seed" --version) in
	'mehc (v0.78.0)')
		# This generation does not recognise Windows source suffixes.
		# Stage the sources applicable to its Unix host.
		source_root="$work/source"
		mkdir -p "$source_root/mehc"
		ln -s "$checkout/stdlib" "$source_root/stdlib"
		groups=
		if [ -f "$checkout/mehc/sources.meh" ]; then
			groups=$(sed -n 's|^@inc \./\(.*\)/\([^/]*\)$|\1/\2|p' "$checkout/mehc/sources.meh")
		fi
		parents=$(printf '%s\n' "$groups" | cut -d/ -f1 | sort -u)
		for source in "$checkout"/mehc/*; do
			case "$source" in *_windows.meh|*_windows_x86_64.meh) continue ;; esac
			if printf '%s\n' "$parents" | grep -Fxq "${source##*/}"; then continue; fi
			ln -s "$source" "$source_root/mehc/${source##*/}"
		done
		for group in $groups; do
			mkdir -p "$source_root/mehc/$group"
			for source in "$checkout/mehc/$group/"*.meh; do
				case "$source" in *_windows.meh|*_windows_x86_64.meh) continue ;; esac
				ln -s "$source" "$source_root/mehc/$group/${source##*/}"
			done
		done
		;;
	esac
	seed_args=$(meh_compiler_build_args "$seed")
	cd "$source_root"
	"$seed" build $seed_args mehc/ --stdlib "$checkout/stdlib" -o "$output" "$@"
)
