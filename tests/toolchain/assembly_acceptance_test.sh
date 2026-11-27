#!/bin/sh
# Inventory keeps going after failures. Gate requires an execution allowlist
# and runtime execution for every requested OS/architecture.
# ASSEMBLY_EXEC_GUARD receives OS, linker (mld), compiler and its arguments.
# The guarded builds use the in-process linker on every target.
# ASSEMBLY_RUNNER receives OS/ARCH and the linked executable.
# For the Linux CPU smoke test, it also receives ASSEMBLY_RUNNER_CPU=cortex-a76.
# ASSEMBLY_QEMU_AARCH64 can select a QEMU user-mode binary for that test.
# Set ASSEMBLY_{DARWIN,LINUX_ARM64,LINUX_AMD64,FREEBSD_ARM64,FREEBSD_AMD64}_SYSROOT
# for cross links. Set ASSEMBLY_LINUX_LIBC=musl for Alpine sysroots.
# Select reference cross tools with ASSEMBLY_GAS_ARM64, ASSEMBLY_GAS_AMD64,
# ASSEMBLY_GCC_ARM64 and ASSEMBLY_GCC_AMD64.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures="$root/tests/toolchain/fixtures/assembly_acceptance"
compiler=${1:?usage: assembly_acceptance_test.sh COMPILER inventory|gate [OS/ARCH ...]}
compiler=$(realpath "$compiler")
mode=${2:-inventory}
case "$mode" in inventory|gate) ;; *) exit 2 ;; esac
if [ "$#" -gt 2 ]; then shift 2
else set -- linux/arm64 linux/amd64 darwin/arm64 darwin/amd64 freebsd/arm64 freebsd/amd64
fi

export TMPDIR=/tmp/meh-build
mkdir -p "$TMPDIR"
sh "$root/scripts/check-build-size.sh"
work=$(mktemp -d "$TMPDIR/meh-assembly-acceptance.XXXXXX")
trap 'sh "$root/scripts/check-build-size.sh"; printf "Assembly inventory and reproducers: %s\n" "$work"' EXIT
export MEH_CACHE_DIR="$work/cache"
unset MEH_BACKEND
. "$fixtures/cases.sh"
. "$fixtures/reference.sh"
llvm_ar=${ASSEMBLY_AR:-llvm-ar}
nm=${ASSEMBLY_NM:-llvm-nm}
objdump=${ASSEMBLY_OBJDUMP:-llvm-objdump}
readobj=${ASSEMBLY_READOBJ:-llvm-readobj}
dwarf=${ASSEMBLY_DWARFDUMP:-llvm-dwarfdump}
mc=${ASSEMBLY_MC:-llvm-mc}
clang=${ASSEMBLY_CLANG:-clang}
repo_revision=$(git -C "$root" rev-parse HEAD)
failures=0
printf 'target\tcase\tphase\tresult\trevision\toptions\texpectation\n' > "$work/inventory.tsv"

report()
{
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$target" "$id" "$1" "$2" "$revision" "$options" "$comparison" | tee -a "$work/inventory.tsv"
	if [ "$2" != pass ]; then failures=$((failures + 1)); fi
}

configure_guard()
{
	[ "$mode" = gate ] || return 0
	if [ -n "${ASSEMBLY_EXEC_GUARD:-}" ]; then return 0; fi
	if [ "$(uname -s)" != Darwin ]; then
		echo 'Gate requires ASSEMBLY_EXEC_GUARD on Linux and FreeBSD' >&2
		exit 2
	fi
	{
		echo '(version 1)(allow default)(deny process-exec)'
		printf '(allow process-exec (literal "%s"))\n' "$compiler"
	} > "$work/exec.sb"
	if /usr/bin/sandbox-exec -f "$work/exec.sb" /usr/bin/true > "$work/guard-denied.log" 2>&1; then
		echo 'Execution allowlist permitted its negative control' >&2
		exit 2
	fi
	mehc --version > "$work/guard.log" 2>&1 || { cat "$work/guard.log" >&2; exit 2; }
}

mehc()
{
	if [ "$mode" = inventory ]; then "$compiler" "$@"
	elif [ -n "${ASSEMBLY_EXEC_GUARD:-}" ]; then "$ASSEMBLY_EXEC_GUARD" "$platform" "$linker" "$compiler" "$@"
	else /usr/bin/sandbox-exec -f "$work/exec.sb" "$compiler" "$@"
	fi
}

build()
{
	entry=$1
	shift
	if [ -n "$sysroot" ]; then set -- "$@" --sysroot "$sysroot"; fi
	if [ -n "$cpu" ]; then set -- "$@" --cpu "$cpu"; fi
	for token in $extra; do
		case "$token" in -D*) set -- "$@" "$token" ;; esac
	done
	mehc build "$entry" -T "$triple" --stdlib "$root/stdlib" --linker "$linker" \
		--static-runtime --static-stdlib --force -v "$@"
}

snapshot()
(
	case "$comparison" in
		bytes)
			sections=$text_section
			if [ "$id" = freebsd-arm64-crti ]; then sections='.init .fini'; fi
			for section in $sections; do
				"$objdump" -s -j "$section" "$1" > "$1.dump" || return
				bytes=$(sed -nE 's/^ +[[:xdigit:]]+ ([[:xdigit:] ]+)  .*$/\1/p' "$1.dump" | tr -d ' \n')
				[ -n "$bytes" ] || return 1
				printf '%s %s\n' "$section" "$bytes"
			done
			;;
		instructions)
			# Compare decoded operands where GAS and LLVM can choose different
			# legal instruction encodings. Keep assembly metadata separately.
			"$objdump" -d --no-show-raw-insn --no-leading-addr "$1" > "$1.dump" || return
			sed -nE '/^[[:space:]]+[[:alpha:]]/s/^[[:space:]]+//p' "$1.dump"
			;;
		metadata)
			"$readobj" --sections --symbols --relocations --section-groups "$1" > "$1.dump" || return
			# Section ordering, file offsets and local assembler temporaries vary.
			awk -f "$fixtures/metadata.awk" "$1.dump" | LC_ALL=C sort
			;;
		debug|unwind)
			"$dwarf" --debug-line --eh-frame "$1" > "$1.dump" || return
			# Drop record padding and the unrelocated display address after CFA
			# advances. The advance delta and the CFA rules remain comparable.
			awk '/DW_CFA_nop:/ {next}
				/DW_CFA_advance_loc/ {sub(/ to 0x[[:xdigit:]]+$/, "")}
				/DW_CFA_|^[[:space:]]*name:|^0x[[:xdigit:]]+[[:space:]]+[[:digit:]]+[[:space:]]/ {print}' "$1.dump"
			if [ "$comparison" = unwind ]; then
				sed -nE 's/^[[:space:]]*(Augmentation( data)?:|Personality Address:|LSDA Address:)/\1/p' "$1.dump"
				"$readobj" --relocations "$1" > "$1.reloc" || return
				awk -f "$fixtures/metadata.awk" "$1.reloc" | LC_ALL=C sort
			fi
			;;
	esac
)

run_case()
{
	printf '@mod assembly_inventory\n@asm %s "%s"\nfn Control() int64 { ret 42 }\n' "$target" "${source##*/}" > "$case_dir/main.meh"
	if reference "$source" "$case_dir/reference.o" > "$case_dir/reference.log" 2>&1; then
		reference_status=pass
	else
		reference_status=fail
	fi

	build_status=pass
	archive="$case_dir/libprobe.a"
	if [ "$id" = runtime-context ] && [ "$architecture" = amd64 ]; then
		# The context object has runtime references by design. Compare the
		# member emitted by the normal static runtime build.
		printf 'fn main() int64 { ret 0 }\n' > "$case_dir/main.meh"
		build "$case_dir/main.meh" --runtime full -o "$case_dir/runtime-probe" > "$case_dir/build.log" 2>&1 || build_status=fail
		archive=$(sed -nE 's|^BUILD .* -> (.*[/]libmeh_runtime\.a): .*|\1|p' "$case_dir/build.log" | head -1)
	else
		build "$case_dir/main.meh" --runtime none -o "$archive" > "$case_dir/build.log" 2>&1 || build_status=fail
	fi
	if grep -Eq " -c .*$(basename "$source") | $(basename "$source") -o " "$case_dir/build.log"; then
		report routing external-assembler
	elif grep -Eq "missing or non-executable tool '[^']*(clang|gcc|cc|as|cpp)(-[0-9]+)?'" "$case_dir/build.log"; then
		report routing external-assembler-required
	elif [ "$comparison" = reject ]; then
		if [ "$reference_status" = fail ] && [ "$build_status" = fail ] &&
			grep -Fq 'unknown directive' "$case_dir/reference.log" &&
			grep -Fq 'unsupported assembly directive' "$case_dir/build.log" && [ ! -e "$case_dir/libprobe.a" ]; then
			report syntax pass
		else
			report syntax unexpected-result
		fi
	elif [ "$reference_status" = fail ]; then
		report reference reference-failed
	elif [ "$build_status" = fail ]; then
		if grep -Eq 'error: (arm64obj|amd64obj|elfobj|macho):' "$case_dir/build.log"; then
			report object rejected
		elif grep -Eq '/probe\.[sS]:[0-9]+:' "$case_dir/build.log"; then
			report syntax rejected
		elif grep -Fq 'requires MEH_BACKEND_OBJECT_ONLY=1' "$case_dir/build.log"; then
			report routing native-archive-unavailable
		else
			report routing build-failed
		fi
	else
		if [ "$id" = runtime-context ] && [ "$architecture" = amd64 ]; then
			member=$(runtime_context_member "$archive")
		else
			member=$("$llvm_ar" t "$archive" | awk '/^mehc-lib-native-.*\.o$/ {print; exit}')
		fi
		if [ -z "$member" ]; then report routing assembly-object-missing; return; fi
		"$llvm_ar" p "$archive" "$member" > "$case_dir/mehc.o"
		if snapshot "$case_dir/reference.o" > "$case_dir/reference.normal" &&
			snapshot "$case_dir/mehc.o" > "$case_dir/mehc.normal" &&
			test -s "$case_dir/reference.normal" && cmp -s "$case_dir/reference.normal" "$case_dir/mehc.normal"; then
			report "$phase" pass
		else
			case "$comparison" in bytes|instructions) report encoding mismatch ;; *) report object mismatch ;; esac
		fi
	fi
}

runtime_context_member()
{
	[ -f "$1" ] || return 0
	for candidate in $("$llvm_ar" t "$1"); do
		case "$candidate" in mehc-lib-native-*.o) ;; *) continue ;; esac
		"$llvm_ar" p "$1" "$candidate" > "$case_dir/context-candidate.o"
		if "$nm" --defined-only "$case_dir/context-candidate.o" | grep -Eq ' [Tt] _?meh_frame_base$'; then
			printf '%s\n' "$candidate"
			return
		fi
	done
}

new_case()
{
	case_dir="$work/$platform-$architecture/$id"
	mkdir -p "$case_dir"
}

add_case()
{
	id=$1 phase=$2 comparison=$3
	revision=$repo_revision
	extra=${6:-}
	options="$triple ${cpu:-generic} $extra"
	engine=llvm
	new_case
	source="$case_dir/probe.${5:-s}"
	{
		printf '.text\n'
		# Metadata probes use the same explicit alignment across formats.
		if [ "$comparison" = metadata ]; then printf '.p2align 2\n'; fi
		printf '%s\n' "$4"
	} > "$source"
	printf '.byte 42\n' > "$case_dir/included.inc"
	run_case
}

runtime_case()
{
	id=runtime-execution revision=$repo_revision
	runner_cpu=
	if [ "${1:-}" = features ]; then id=cortex-a76-qemu; runner_cpu=cortex-a76; fi
	options="$triple ${cpu:-generic} --runtime full"
	comparison=exit-zero
	new_case
	symbol=assembly_answer
	[ "$platform" != darwin ] || symbol=_$symbol
	case "$architecture" in arm64) body='mov x0, #42';; amd64) body='movl $42, %eax';; esac
	if [ -n "$runner_cpu" ]; then
		cp "$fixtures/../cortex_a76/features.s" "$case_dir/probe.s"
	else
		printf '.text\n.globl %s\n%s:\n%s\nret\n' "$symbol" "$symbol" "$body" > "$case_dir/probe.s"
	fi
	printf '@asm %s "probe.s"\n' "$target" > "$case_dir/main.meh"
	if [ "$architecture" = amd64 ]; then
		cat >> "$case_dir/main.meh" <<'MEH'
extern fn assembly_answer() int64
fn main() int64
{
	if len(argv) != 0 { ret 1 }
	ret assembly_answer() - 42
}
MEH
	else
		cat >> "$case_dir/main.meh" <<'MEH'
extern fn assembly_answer() int64
fn result(out:chan[int64]) { out <- 40 }
fn main() int64
{
	out = new(chan[int64], 1)
	child = co result(out)
	answer = <-out
	wait(child)
	close(out)
	free(out)
	ret answer + assembly_answer() - 82
}
MEH
	fi
	if ! build "$case_dir/main.meh" --runtime full -o "$case_dir/probe" > "$case_dir/build.log" 2>&1; then
		report routing runtime-build-failed
	elif [ -n "$runner_cpu" ] && [ -n "${ASSEMBLY_QEMU_AARCH64:-}" ]; then
		set -- -cpu "$runner_cpu"
		if [ -n "$sysroot" ]; then set -- "$@" -L "$sysroot"; fi
		if "$ASSEMBLY_QEMU_AARCH64" "$@" "$case_dir/probe" > "$case_dir/run.log" 2>&1; then report runtime pass
		else report runtime execution-failed; fi
	elif [ -n "${ASSEMBLY_RUNNER:-}" ]; then
		if ASSEMBLY_RUNNER_CPU="$runner_cpu" "$ASSEMBLY_RUNNER" "$target" "$case_dir/probe" > "$case_dir/run.log" 2>&1; then report runtime pass
		else report runtime execution-failed; fi
	elif [ -n "$runner_cpu" ]; then
		report runtime runner-needed
	elif [ "$platform" = "$(uname -s | tr '[:upper:]' '[:lower:]')" ] &&
		{ [ "$platform" = darwin ] || [ "$architecture" = "$host_arch" ]; }; then
		if "$case_dir/probe" > "$case_dir/run.log" 2>&1; then report runtime pass
		else report runtime execution-failed; fi
	else
		report runtime runner-needed
	fi
}

mixed_case()
{
	id=mixed-routing revision=$repo_revision options="$triple ${cpu:-generic}"
	comparison=in-tree-assembly
	new_case
	printf '@mod assembly_inventory\n@asm %s "probe.s"\nfn Control() int64 { ret 42 }\n' "$target" > "$case_dir/main.meh"
	printf '.text\n.byte 42\n' > "$case_dir/probe.s"
	printf 'int assembly_mixed_control(void) { return 42; }\n' > "$case_dir/probe.c"
	# Foreign C compilation is intentional in this audit. Check each job's
	# source in the verbose build log to distinguish the assembler route.
	status=pass
	(
		mode=inventory
		build "$case_dir/main.meh" --runtime none -o "$case_dir/libprobe.a"
	) > "$case_dir/build.log" 2>&1 || status=build-failed
	if grep -Eq ' -c .*probe\.s | probe\.s -o ' "$case_dir/build.log"; then status=external-assembler; fi
	report routing "$status"
}

discover_plugin_sysroot()
{
	plugin_id=$1
	for root_dir in "${MEH_PLUGIN_DIR:-}" "${XDG_CACHE_HOME:+$XDG_CACHE_HOME/meh/plugins}" "$HOME/.cache/meh/plugins"; do
		[ -n "$root_dir" ] || continue
		for candidate in "$root_dir/$plugin_id"@*; do
			if [ -d "$candidate" ]; then
				printf '%s\n' "$candidate"
				return 0
			fi
		done
	done
}

case "$(uname -m)" in x86_64|amd64) host_arch=amd64 ;; aarch64|arm64) host_arch=arm64 ;; *) host_arch=unknown ;; esac
for target do
	platform=${target%/*}; architecture=${target#*/}
	case "$architecture" in
		arm64|aarch64) architecture=arm64; arch_elf=aarch64 ;;
		amd64|x86_64) architecture=amd64; arch_elf=x86_64 ;;
		*) exit 2 ;;
	esac
	target="$platform/$architecture"
	cpu=${ASSEMBLY_ARM64_CPU:-}
	[ "$architecture" = arm64 ] || cpu=
	unset MEH_BACKEND MEH_AMD64_CALLABLE_ABI
	if [ "$target" = freebsd/amd64 ]; then
		# Use the same native backend selection as the release package.
		export MEH_BACKEND=amd64-native MEH_AMD64_CALLABLE_ABI=checked
	fi
	linker=mld
	text_section=.text
	case "$platform" in
		darwin)
			triple="$arch_elf-apple-macos15.0"
			text_section=__text
			sysroot=${ASSEMBLY_DARWIN_SYSROOT:-}
			if [ -z "$sysroot" ] && [ "$(uname -s)" = Darwin ]; then sysroot=$(xcrun --sdk macosx --show-sdk-path); fi
			;;
		linux)
			triple="$arch_elf-unknown-linux-${ASSEMBLY_LINUX_LIBC:-gnu}"
			case "$architecture" in arm64) sysroot=${ASSEMBLY_LINUX_ARM64_SYSROOT:-} ;; amd64) sysroot=${ASSEMBLY_LINUX_AMD64_SYSROOT:-} ;; esac
			if [ -z "$sysroot" ] && [ "${ASSEMBLY_LINUX_LIBC:-gnu}" = musl ]; then
				sysroot=$(discover_plugin_sysroot "toolchain.$arch_elf-linux-musl" || true)
			fi
			;;
		freebsd)
			triple="$arch_elf-unknown-freebsd"
			case "$architecture" in arm64) sysroot=${ASSEMBLY_FREEBSD_ARM64_SYSROOT:-} ;; amd64) sysroot=${ASSEMBLY_FREEBSD_AMD64_SYSROOT:-} ;; esac
			if [ -z "$sysroot" ]; then
				sysroot=$(discover_plugin_sysroot "toolchain.freebsd-$architecture" || true)
			fi
			;;
		*) exit 2 ;;
	esac
	configure_guard
	local_cases
	repo_cases
	upstream_cases < "$fixtures/upstream.tsv"
	compiler_cases
	mixed_case
	runtime_case
	if [ "$target" = linux/arm64 ] && [ "$cpu" = cortex-a76 ]; then runtime_case features; fi
done
printf '%s cases need attention\n' "$failures"
[ "$mode" = inventory ] || [ "$failures" -eq 0 ]
