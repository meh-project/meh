# Sourced by assembly_acceptance_test.sh. Run references outside the execution
# allowlist. Select the pinned GNU assembler with ASSEMBLY_GAS_ARM64 or
# ASSEMBLY_GAS_AMD64 when it is installed under a nonstandard name.
reference()
(
	input=$1 output=$2
	cd "$case_dir"
	set --
	if [ -n "$cpu" ]; then set -- "-mcpu=$cpu"; fi
	case "$engine:${input##*.}" in
		gas:*)
			case "$architecture" in
				arm64) assembler=${ASSEMBLY_GAS_ARM64:-aarch64-linux-gnu-as} ;;
				amd64) assembler=${ASSEMBLY_GAS_AMD64:-x86_64-linux-gnu-as} ;;
			esac
			if ! command -v "$assembler" >/dev/null 2>&1 ||
				! "$assembler" --version | grep -Eq ' 2\.45([[:space:]]|$)'; then
				echo 'GNU assembler 2.45 is required for this reference' >&2
				exit 1
			fi
			"$assembler" $extra "$@" -o "$output" "$input"
			;;
		*:S)
			if [ -n "$sysroot" ]; then set -- "$@" "--sysroot=$sysroot"; fi
			# Word splitting is intentional for options from the checked-in corpus.
			"$clang" --target="$triple" "$@" $extra -c "$input" -o "$output"
			;;
		*)
			"$mc" --version | grep -Eq ' 23\.1\.6([[:space:]]|$)' || {
				echo 'LLVM MC 23.1.6 is required for this reference' >&2
				exit 1
			}
			"$mc" -triple="$triple" "$@" $extra -filetype=obj -o "$output" "$input"
			;;
	esac
)

fetch_source()
(
	repo=$1 rev=$2 location=$3 destination=$4
	case "$repo" in
		llvm) url="https://raw.githubusercontent.com/llvm/llvm-project/$rev/$location" ;;
		gas) url="https://gnu.googlesource.com/binutils-gdb/+/refs/tags/$rev/$location?format=TEXT" ;;
		musl) url="https://git.musl-libc.org/cgit/musl/plain/$location?h=$rev" ;;
		freebsd) url="https://raw.githubusercontent.com/freebsd/freebsd-src/$rev/$location" ;;
		*) exit 2 ;;
	esac
	if [ ! -s "$destination" ]; then
		curl --fail --silent --show-error --location --retry 2 --max-time 25 "$url" -o "$destination.download" || exit
		if [ "$repo" = gas ]; then
			openssl base64 -d -A -in "$destination.download" -out "$destination.decoded" || exit
			rm "$destination.download"
			mv "$destination.decoded" "$destination"
		else
			mv "$destination.download" "$destination"
		fi
	fi
)

upstream_cases()
{
	mkdir -p "$work/upstream"
	while IFS='|' read -r id fixture_arch format repo revision location extra; do
		case "$id" in '#'*) continue ;; esac
		[ "$architecture" = "$fixture_arch" ] || continue
		case "$format:$platform" in all:*|elf:linux|elf:freebsd|freebsd:freebsd) ;; *) continue ;; esac
		phase=syntax comparison=bytes engine=llvm
		if [ "$repo" = gas ]; then engine=gas; comparison=instructions; fi
		options="$triple ${cpu:-generic} $extra ($location)"
		new_case
		download="$work/upstream/$id.${location##*.}"
		if ! fetch_source "$repo" "$revision" "$location" "$download" > "$case_dir/download.log" 2>&1; then
			report reference source-unavailable
			continue
		fi
		source="$case_dir/probe.${location##*.}"
		if [ "$id" = llvm-arm64-encoding ] && [ "$platform" != darwin ]; then
			# The upstream FileCheck annotations use Mach-O comment syntax.
			sed '/^[[:space:]]*;/d' "$download" > "$source"
			options="$options (Mach-O comment lines omitted)"
		elif [ "$id" = gas-arm64-lse ]; then
			# Apply the corpus's reference -march to both assemblers.
			{ printf '.arch armv8.1-a\n'; cat "$download"; } > "$source"
		else
			cp "$download" "$source"
		fi
		if [ "$id" = compiler-rt-arm64-lse ]; then
			if ! fetch_source llvm "$revision" compiler-rt/lib/builtins/assembly.h "$work/upstream/assembly.h" >> "$case_dir/download.log" 2>&1; then
				report reference source-unavailable
				continue
			fi
			cp "$work/upstream/assembly.h" "$case_dir"
		fi
		run_case
	done
}

repo_cases()
{
	case "$architecture" in arm64) suffix=arm64 ;; amd64) suffix=x86_64 ;; esac
	for unit in context syscall; do
		id="runtime-$unit" phase=encoding comparison=bytes engine=llvm extra= revision=$repo_revision
		options="$triple ${cpu:-generic} (stdlib/runtime/asm/${unit}_${platform}_${suffix}.s)"
		new_case
		source="$case_dir/probe.s"
		cp "$root/stdlib/runtime/asm/${unit}_${platform}_${suffix}.s" "$source"
		run_case
	done
}

compiler_cases()
{
	for family in clang gcc; do
		id="$family-output" phase=syntax comparison=bytes engine=llvm extra=
		new_case
		case "$family:$platform:$architecture" in
			clang:*) frontend=$clang; target_flag="--target=$triple" ;;
			gcc:linux:arm64) frontend=${ASSEMBLY_GCC_ARM64:-aarch64-linux-${ASSEMBLY_LINUX_LIBC:-gnu}-gcc}; target_flag= ;;
			gcc:linux:amd64) frontend=${ASSEMBLY_GCC_AMD64:-x86_64-linux-${ASSEMBLY_LINUX_LIBC:-gnu}-gcc}; target_flag= ;;
			# Linux GCC output covers ELF. A GCC Darwin or FreeBSD cross
			# compiler is outside the selected compiler-output corpus.
			*) continue ;;
		esac
		if [ "$family" = gcc ]; then engine=gas; comparison=instructions; fi
		source="$case_dir/probe.s"
		set -- -S -O2 -g -fPIC -fasynchronous-unwind-tables
		if [ "$architecture:$platform" = amd64:linux ]; then set -- "$@" -fcf-protection=branch; fi
		if [ -n "$cpu" ]; then set -- "$@" "-mcpu=$cpu"; fi
		options="$triple $*"
		revision=unavailable
		if ! command -v "$frontend" >/dev/null 2>&1; then report reference compiler-unavailable; continue; fi
		revision=$("$frontend" --version | sed -n '1p')
		if ! "$frontend" $target_flag "$@" "$fixtures/compiler.c" -o "$source" > "$case_dir/frontend.log" 2>&1; then
			report reference compiler-failed
			continue
		fi
		run_case
	done
}
