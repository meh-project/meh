#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_shared_runtime_test.sh COMPILER TARGET SYSROOT RUNNER}
target=${2:?Linux or FreeBSD amd64 target triple required}
sysroot=${3:?target sysroot required}
runner=${4:?runner taking the executable, runtime and worker count required}
cc=$(sh "$root/scripts/llvm-tool.sh" clang "${AMD64_HOSTED_CC:-}" "$target")
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${AMD64_HOSTED_LD:-}" "$target")
reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf "${AMD64_HOSTED_READELF:-}" "$target")
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-shared.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'amd64 shared runtime test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
mkdir -p "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract llvm-ar llvm-strip; do ln -s blocked "$work/deny/bin/$tool"; done
export MEH_BACKEND=amd64-native MEH_AMD64_CALLABLE_ABI=checked MEH_AMD64_PIPELINE=registers
export MEH_LLVM_PREFIX="$work/deny" MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
export PATH="$work/deny/bin:$PATH"
for fixture in string_channels crypto_coroutine synchronisation numeric_strings benchmark_workers byte_views byte_resize crc_ranges libm synchronous_owners synchronous_construction class_teardown class_list_iteration class_list_owners callable_field_cancellation local_pair_cancellation record_cancellation byte_view_cancellation coroutine_string_operand_lifetimes closure_cancellation callable_results_cancellation string_tuple_cancellation parallel_assignment_cancellation map_replacement map_mutation_cancellation list_mutation_cancellation managed_list_cancellation coroutine_defer_lifetimes coroutine_multi_return_lifetimes coroutine_constructor_lifetimes coroutine_capture_lifetimes interface_constructor_cancellation borrowed_method_collections interface_call_arguments iteration_cancellation coroutine_map_read_lifetimes coroutine_any_map_read_lifetimes list_append_cancellation indexed_list_append_cancellation nested_map_cancellation deep_collections_cancellation nested_list_cancellation coroutine_nested_read_lifetimes runtime_call_cancellation coroutine_identity_lifetimes coroutine_format_lifetimes coroutine_template_lifetimes coroutine_scalar_union_lifetimes coroutine_syntax_list_lifetimes coroutine_affine_buffer_lifetimes coroutine_callable_list_lifetimes coroutine_global_lifetimes coroutine_byte_string_lifetimes coroutine_record_list_lifetimes coroutine_buffer_field_lifetimes coroutine_string_range_lifetimes coroutine_computed_mutation coroutine_literal_record_lifetimes coroutine_field_conversion_lifetimes coroutine_append_lifetimes coroutine_weak_field_lifetimes coroutine_list_slice_lifetimes coroutine_record_owner_store coroutine_nested_owner_lifetimes coroutine_discard_lifetimes coroutine_map_presence_lifetimes owned_arguments owned_results class_construction borrowed_construction interface_field_replacement interface_reads owned_collections private_map_fields elf_layout_maps synchronous_runtime regex_runtime embed_assets descriptors system_io process_calls process_exit; do
	source="$root/tests/toolchain/fixtures/amd64_hosted/$fixture/main.meh"
	case "$fixture" in coroutine_*) source="$root/tests/toolchain/fixtures/$fixture/main.meh" ;; esac
	"$compiler" build "$source" --stdlib "$root/stdlib" \
		--target "$target" --runtime full --static-stdlib --strip never --cc "$cc" --linker "$linker" --sysroot "$sysroot" \
		-o "$work/programme"
	runtime=$(find "$work" -type f -name libmeh_runtime_full.so)
	test -f "$runtime"
	"$reader" -d "$work/programme" "$runtime" > "$work/dependencies"
	grep -q 'NEEDED.*\[libmeh_runtime_full.so\]' "$work/dependencies"
	grep -q 'SONAME.*\[libmeh_runtime_full.so\]' "$work/dependencies"
	if grep -q TEXTREL "$work/dependencies"; then
		printf 'Unexpected text relocations in native amd64 shared runtime build\n' >&2
		exit 1
	fi
	if [ "$fixture" = byte_views ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		grep -q 'UND[[:space:]]*mehfn\.bytesView$' "$work/symbols"
		grep -q 'UND[[:space:]]*mehfn\.CopyBytes$' "$work/symbols"
	fi
	if [ "$fixture" = byte_view_cancellation ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		grep -q 'UND[[:space:]]*meh\.amd64\.sync\.bytesView$' "$work/symbols"
	fi
	if [ "$fixture" = byte_resize ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for name in bytesGrow bytesSetlen; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$name$" "$work/symbols"
		done
	fi
	if [ "$fixture" = synchronisation ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		grep -q 'UND[[:space:]]*mehfn\.coroPollingYield$' "$work/symbols"
	fi
	if [ "$fixture" = numeric_strings ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for operation in atoi atou atof fmtFloatString fmtRender; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$operation\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = class_teardown ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for entry in beginOwnedTeardown endOwnedTeardown; do
			grep -q "UND[[:space:]]*meh\\.amd64\\.sync\\.$entry\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = crc_ranges ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for name in meh_crc32_ieee_available meh_crc32_ieee meh_crc32_ieee_update; do
			grep -q "UND[[:space:]]*meh\\.amd64\\.crc\\.$name\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = libm ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		grep -q 'UND[[:space:]]*meh_native_math_host$' "$work/symbols"
	fi
	if [ "$fixture" = synchronous_owners ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for operation in strConcat strAppend strPrepend strByte bytesNew bytesAppend bytesSlice listNew listGrow listReleaseWords listReleaseStrings listLastReference listTeardownFree fmtIntString fmtUintString; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$operation\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = owned_collections ] || [ "$fixture" = private_map_fields ] || [ "$fixture" = elf_layout_maps ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for operation in mapGet mapNew mapRetain mapLastReference mapTeardownFree mapPrepareWrite mapWriteIndex mapWriteCell; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$operation\$" "$work/symbols"
		done
		if [ "$fixture" = elf_layout_maps ]; then
			if grep -Eq 'UND[[:space:]]*mehfn\.map(Release|Set)$' "$work/symbols"; then
				printf 'ELF layout unexpectedly imports generic map callbacks\n' >&2
				exit 1
			fi
		else
			grep -q 'UND[[:space:]]*meh\.amd64\.sync\.mapLen$' "$work/symbols"
		fi
		"$reader" --dyn-syms --wide "$runtime" > "$work/symbols"
		awk '$NF == "mehfn.mapIter" { entry = $2 }
		     $NF == "meh.amd64.sync.mapIter" { alias = $2 }
		     END { exit !(entry != "" && entry == alias) }' "$work/symbols"
	fi
	if [ "$fixture" = embed_assets ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		grep -q 'UND[[:space:]]*mehfn\.embedRegister$' "$work/symbols"
		grep -q 'UND[[:space:]]*meh\.amd64\.embed\.read$' "$work/symbols"
		for operation in runtimeEmbedExists runtimeEmbedIsdir runtimeEmbedReaddir; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$operation\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = synchronous_runtime ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for operation in envstr envbool envint envfloat componentsUTC utcDaysFromCivil BuilderReserve checkedLengthAdd checkedLengthMultiply \
			parseUint skipLeadingSpace skipTrailingSpace isBaseDigit baseDigitVal syscallNativeInt bytesReserve bufferReserve \
			envGetInto runtimeEnvSetInto runtimeEnvUnsetInto DefaultFormatSpec RenderScalar coroStateLockEnter coroStateLockExit coroProgramIsDone \
			syscallStringData syscallListData syscallListLength CopyBytes runtimeRawAlloc bytesView fmtDestinationAnsi syscallClose \
			runtimeWriteLiteral now nano clock weakStore; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$operation\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = regex_runtime ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for operation in Match Find FindAll FindIndex FindAllIndex FindSubmatch FindAllSubmatch FindSubmatchIndex FindAllSubmatchIndex Replace Split; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.Regex$operation\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = descriptors ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for name in syscallClose syscallDescriptorDupTo syscallDescriptorCloseOnExec syscallDescriptorSetCloseOnExec \
			syscallDescriptorNonBlocking syscallDescriptorSetNonBlocking syscallCreateExclusive syscallOpenFd syscallOpenPrivateFd \
			syscallSetProcessGroup syscallExecutableAccess syscallFlush syscallDescriptorPipe syscallPollMany syscallRead \
			syscallWrite syscallWriteStr syscallSeek syscallReadlinkPath; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$name\$" "$work/symbols"
		done
		grep -q 'UND[[:space:]]*meh\.amd64\.syscall6$' "$work/symbols"
		if grep -q 'UND[[:space:]]*mehfn\.syscall$' "$work/symbols"; then
			printf 'Raw syscall unexpectedly uses a movable runtime entry\n' >&2
			exit 1
		fi
	fi
	if [ "$fixture" = iteration_cancellation ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for name in mapIter setIter; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$name\$" "$work/symbols"
		done
	fi
	if [ "$fixture" = system_io ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for name in syscallHostUname syscallReadline syscallNetLocalAddress syscallNetPeerAddress syscallNetRecvFrom; do
			grep -q "UND[[:space:]]*meh\.amd64\.io\.$name\$" "$work/symbols"
		done
		for name in syscallNetAddress syscallNetConnect syscallNetConnectType syscallNetConnectUnix syscallNetBindListen \
			syscallNetBindUnix syscallNetBindDatagram syscallNetAccept syscallNetTimeout syscallNetTimeoutMillis; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$name\$" "$work/symbols"
		done
		grep -q 'UND[[:space:]]*meh\.amd64\.sync\.syscallHostRandom$' "$work/symbols"
		for name in syscallHostStrerror syscallHostSetTerminalState syscallHostSetForegroundGroup syscallHostTerminalMode \
			syscallHostRawTerminalState syscallHostTerminalControl syscallHostSetTerminalControl; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$name\$" "$work/symbols"
		done
		grep -q 'UND[[:space:]]*meh\.amd64\.sync\.syscallRemovePath$' "$work/symbols"
	fi
	if [ "$fixture" = process_calls ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		for name in runtimeRunCapture runtimeRunCaptureProgress syscallProcessSpawn syscallProcessSpawnConfigured; do
			grep -q "UND[[:space:]]*meh\.amd64\.io\.$name\$" "$work/symbols"
		done
		for name in processWait processWaitTimeout; do
			grep -q "UND[[:space:]]*mehfn\.$name\$" "$work/symbols"
		done
		for name in processWaitEvent syscallProcessPipe; do
			grep -q "UND[[:space:]]*meh\.amd64\.sync\.$name\$" "$work/symbols"
		done
	fi
	"$compiler" lib abi "$runtime" > "$work/abi.json"
	if [ "$fixture" = process_exit ]; then
		"$reader" --dyn-syms --wide "$work/programme" > "$work/symbols"
		grep -q 'UND[[:space:]]*meh\.amd64\.sync\.runtimeExit$' "$work/symbols"
	fi
	grep -q '"runtimeOwnership":"embedded"' "$work/abi.json"
	for workers in 2 4 10; do
		# The runner forwards guest stdout, stderr and exit status.
		status=0
		"$runner" "$work/programme" "$runtime" "$workers" > "$work/stdout" 2> "$work/stderr" || status=$?
		if [ "$fixture" = process_exit ] && [ "$status" = 37 ] && [ ! -s "$work/stdout" ] && [ ! -s "$work/stderr" ]; then
			continue
		fi
		expected="workers $workers"
		if [ "$fixture" = coroutine_format_lifetimes ]; then expected=$(printf '41 -> 7 #17\n%s' "$expected"); fi
		if [ "$fixture" = process_exit ] || [ "$status" != 0 ] || [ "$(cat "$work/stdout")" != "$expected" ] ||
			[ "$(cat "$work/stderr")" != 'meh leak report: 0 object(s) never freed (0 bytes total)' ]; then
			printf 'Native amd64 shared runtime failed for %s with %s workers (exit %s)\n' "$fixture" "$workers" "$status" >&2
			cat "$work/stdout" "$work/stderr" >&2
			exit 1
		fi
	done
done

# Release clients use the ordinary shared runtime name and policy even when
# the runtime is generated as part of the build.
"$compiler" build "$root/tests/toolchain/fixtures/amd64_hosted/process_exit/main.meh" --stdlib "$root/stdlib" \
	--target "$target" --runtime auto --static-stdlib --strip never --cc "$cc" --linker "$linker" --sysroot "$sysroot" \
	-o "$work/release"
runtime=$(find "$work" -type f -name libmeh_runtime.so)
test -f "$runtime"
"$reader" -d "$work/release" "$runtime" > "$work/dependencies"
grep -q 'NEEDED.*\[libmeh_runtime.so\]' "$work/dependencies"
grep -q 'SONAME.*\[libmeh_runtime.so\]' "$work/dependencies"
if strings "$work/release" "$runtime" | grep -Eq 'MEH_MEMORY_TRACE|MEH_CORO_TRACE|MEH_PROFILE_OUTPUT|meh leak report:'; then
	printf 'Release shared runtime retained optional diagnostics\n' >&2
	exit 1
fi
status=0
"$runner" "$work/release" "$runtime" 4 > "$work/stdout" 2> "$work/stderr" || status=$?
if [ "$status" != 37 ] || [ -s "$work/stdout" ] || [ -s "$work/stderr" ]; then
	printf 'Native amd64 release shared runtime failed (exit %s)\n' "$status" >&2
	cat "$work/stdout" "$work/stderr" >&2
	exit 1
fi
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native amd64 shared runtime passed on %s with 2, 4 and 10 workers\n' "$target"
