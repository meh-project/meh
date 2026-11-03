# Shared release/benchmark gate. Call selfhost_verify ROOT BUILDER WORKDIR.
# WORKDIR must be fresh; logs remain there on success and failure.

selfhost_hash() (
	set -eu
	source=$1
	work=$2
	[ -s "$source" ] || { echo "error: missing or empty compiler: $source" >&2; exit 1; }
	magic=$(od -An -tx1 -N4 "$source") || exit 1
	magic=$(printf '%s' "$magic" | tr -d ' \n') || exit 1
	case "$magic" in
	cffaedfe|cefaedfe|feedfacf|feedface|cafebabe|bebafeca|cafebabf|bfbafeca)
		normalized=$(mktemp "$work/normalized.XXXXXX") || exit 1
		trap 'rm -f "$normalized" "$normalized.content"' EXIT HUP INT TERM
		cp "$source" "$normalized" || exit 1
		signed=$(perl "$SELFHOST_SCRIPTS_DIR/normalise-macho.pl" signature "$normalized") || exit 1
		if [ "$signed" = 1 ]; then
			codesign --remove-signature "$normalized" >&2 || exit 1
		fi
		perl "$SELFHOST_SCRIPTS_DIR/normalise-macho.pl" uuid "$normalized" >"$normalized.content" || exit 1
		source=$normalized.content
		;;
	esac
	# Do not hide hash-command failures behind a pipeline or an empty digest.
	if command -v shasum >/dev/null 2>&1; then
		digest=$(shasum -a 256 "$source") || exit 1
	else
		digest=$(sha256sum "$source") || exit 1
	fi
	digest=${digest%% *}
	[ "${#digest}" = 64 ] || { echo 'error: invalid SHA-256 digest' >&2; exit 1; }
	case "$digest" in *[!0-9a-fA-F]*) echo 'error: invalid SHA-256 digest' >&2; exit 1 ;; esac
	printf '%s\n' "$digest"
)

selfhost_compare() (
	set -eu
	left=$(selfhost_hash "$1" "$3") || { echo "error: cannot hash $1" >&2; exit 1; }
	right=$(selfhost_hash "$2" "$3") || { echo "error: cannot hash $2" >&2; exit 1; }
	if [ "$left" != "$right" ]; then
		printf 'error: compiler content mismatch\n  %s: %s\n  %s: %s\n' "$1" "$left" "$2" "$right" >&2
		exit 1
	fi
)

selfhost_verify() (
	set -eu
	root=$1
	builder=$2
	work=$3
	mkdir -p "$work" || exit 1
	started=$(date +%s)
	version=$("$builder" version 2>/dev/null || "$builder" --version 2>/dev/null || true)
	for stage in first second third; do
		stage_started=$(date +%s)
		echo "==> self-host $stage build (log: $work/$stage.log)"
		mkdir "$work/$stage-cache" || exit 1
		active_cache=$work/$stage-cache
		if [ "${MEH_SELFHOST_STATIC:-0}" = 1 ]; then
			# Runtime diagnostic strings embed this absolute source path. Keep
			# the path fixed while giving each generation fresh cache contents.
			active_cache=$work/build-cache
			mv "$work/$stage-cache" "$active_cache" || exit 1
		fi
		# Only the frozen C++ seed uses the source runtime.
		case "$stage:$version" in
		first:meh\ *) runtime=${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp ;;
		*) runtime= ;;
		esac
		if ! (
			unset MEH_RUNTIME MEH_RUNTIME_LIB
			if [ -n "$runtime" ]; then export MEH_RUNTIME=$runtime; fi
			set --
			if [ "${MEH_SELFHOST_STATIC:-0}" = 1 ]; then set -- --static-runtime --static-stdlib; fi
			if [ -n "${MEH_SELFHOST_CPU:-}" ]; then set -- "$@" "--cpu=$MEH_SELFHOST_CPU"; fi
			if [ -n "${MEH_SELFHOST_LINKER:-}" ]; then set -- "$@" "--linker=$MEH_SELFHOST_LINKER"; fi
			if [ "$(uname -s)" = Darwin ]; then set -- "$@" --macos-version 15.0; fi
			MEH_CACHE_DIR="$active_cache" "$builder" build "$root/mehc/" \
				--stdlib "$root/stdlib" --opt=balanced -o "$work/$stage" --force "$@"
		) >"$work/$stage.log" 2>&1; then
			cat "$work/$stage.log" >&2
			echo "error: $stage self-host build failed after $(( $(date +%s) - stage_started ))s; logs retained in $work" >&2
			exit 1
		fi
		[ -s "$work/$stage" ] && [ -x "$work/$stage" ] || {
			echo "error: $stage build produced no executable; logs retained in $work" >&2
			exit 1
		}
		if [ "$active_cache" != "$work/$stage-cache" ]; then mv "$active_cache" "$work/$stage-cache" || exit 1; fi
		echo "timing: self-host $stage $(( $(date +%s) - stage_started ))s" | tee -a "$work/timings.log"
		builder=$work/$stage
	done
	selfhost_compare "$work/second" "$work/third" "$work" || exit 1
	echo "ok: second and third builds have identical content (fixpoint)"
	echo "timing: self-host gate $(( $(date +%s) - started ))s" | tee -a "$work/timings.log"
)
