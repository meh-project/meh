#!/bin/sh
set -eu
compiler=${1:?usage: arm64_code_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arm64_code_test.sh COMPILER STDLIB}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-arm64-code.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'ARM64 code artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2; cat "$tmp/command.log" >&2; exit 1
	fi
}
mkdir "$tmp/unit"
cat > "$tmp/unit/basic_stubs.meh" <<'MEH'
@mod mehc

fn arm64BasicRecord(t:SType, s:Arm64State) bool { ret false }
fn arm64BasicRecordFieldCode(t:SType, offset:int64, s:Arm64State) Arm64Code { ret new Arm64Code }
fn arm64BasicRecordTemporary(t:SType, zero:bool, s:Arm64State) Arm64Code { ret new Arm64Code }
fn arm64BasicOwnedResult(sig:TestSignature, s:Arm64State) bool { ret false }
fn arm64BasicReturnCode(t:SType, index:int64, s:Arm64State) Arm64Code { ret new Arm64Code }
fn arm64ReserveBasicFrame(size:int64, s:Arm64State) int64 { ret 0 }
MEH
printf '@mod mehc\n' > "$tmp/unit/local_node_type.meh"
sed -n '/^fn arm64LocalNodeType(/,/^}/p' "$root/mehc/arm64_backend_locals.meh" >> "$tmp/unit/local_node_type.meh"
printf '@mod mehc\n@inc strings\n' > "$tmp/unit/ownership_dependencies.meh"
sed -n '/^fn arm64CancellationValueType(/,/^}/p' "$root/mehc/arm64_cancellation.meh" >> "$tmp/unit/ownership_dependencies.meh"
sed -n '/^fn arm64FunctionKey(/,/^}/p' "$root/mehc/arm64_backend_calls.meh" >> "$tmp/unit/ownership_dependencies.meh"
sed -n '/^class Arm64BufferCancellation$/,/^}/p; /^class Arm64BufferCancellationOwner$/,/^}/p' "$root/mehc/arm64_buffer_cancellation.meh" >> "$tmp/unit/ownership_dependencies.meh"
cp "$root/mehc/arm64_code.meh" "$root/mehc/arm64_expression_code.meh" "$root/mehc/arm64_local_value_code.meh" "$root/mehc/arm64_stack_instructions.meh" "$root/mehc/arm64_stack_loads.meh" "$root/mehc/arm64_constants.meh" "$root/mehc/arm64_instruction_output.meh" "$root/tests/toolchain/fixtures/arm64_code_unit.meh" "$root/tests/toolchain/fixtures/arm64_expression_code_unit.meh" "$root/tests/toolchain/fixtures/arm64_local_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_normalise_code.meh" "$root/tests/toolchain/fixtures/arm64_normalise_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_boolean_normalisation.meh" "$tmp/unit/"
cp "$root/mehc/arm64_cast_code.meh" "$root/tests/toolchain/fixtures/arm64_cast_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_unary_code.meh" > "$tmp/unit/unary.meh"
cp "$root/tests/toolchain/fixtures/arm64_unary_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_boolean_code.meh" > "$tmp/unit/boolean.meh"
{
	printf '@mod mehc\n'
	sed -n '/^fn arm64ConstantKey(/,/^}/p' "$root/mehc/arm64_backend_symbols.meh"
	sed -n '/^fn arm64ConstantBool(/,/^}/p; /^fn arm64ConstantNatural(/,/^}/p; /^fn arm64ConstantBoolValue(/,/^}/p' "$root/mehc/arm64_constant_branches.meh"
} > "$tmp/unit/constant_boolean.meh"
cp "$root/tests/toolchain/fixtures/arm64_boolean_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_condition_code.meh" > "$tmp/unit/condition.meh"
cp "$root/mehc/arm64_integer_operands.meh" "$root/tests/toolchain/fixtures/arm64_condition_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_control_code.meh" "$root/tests/toolchain/fixtures/arm64_control_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_raw_access_code.meh" "$root/tests/toolchain/fixtures/arm64_raw_access_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_leaf_inline_code.meh" "$tmp/unit/"
cp "$root/mehc/arm64_register_copy_liveness.meh" "$tmp/unit/"
cp "$root/mehc/arm64_dead_scalar_stores.meh" "$root/tests/toolchain/fixtures/arm64_dead_scalar_stores_unit.meh" "$tmp/unit/"
printf '@mod mehc\n' > "$tmp/unit/class_defaults.meh"
sed -n '/^fn ImplicitClassDefault(/,/^}/p; /^fn ClassConstructionCallsInit(/,/^}/p' "$root/mehc/compiler/class_defaults.meh" | sed 's/StructInfo/ConstructionInfo/g' >> "$tmp/unit/class_defaults.meh"
cp "$root/tests/toolchain/fixtures/arm64_copy_liveness_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ConstantInitialiser/rawMockConstantInitialiser/g' -e 's/arm64TsanReadCode/rawMockReadCode/g' -e 's/arm64TsanWriteCode/rawMockWriteCode/g' "$root/mehc/arm64_raw_scalar_code.meh" > "$tmp/unit/raw_scalar.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64TsanReadCode/rawMockReadCode/g' -e 's/arm64TsanWriteCode/rawMockWriteCode/g' -e 's/arm64ReleaseStringTemporaryCode/genericReleaseStringTemporaryCode/g' -e 's/arm64ReleaseClassTemporaryCode/genericReleaseClassTemporaryCode/g' -e 's/arm64ReleaseInterfaceTemporaryCode/genericReleaseInterfaceTemporaryCode/g' -e 's/arm64ReleaseCollectionTemporaryCode/genericReleaseCollectionTemporaryCode/g' "$root/mehc/arm64_raw_generic_code.meh" > "$tmp/unit/raw_generic.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64RetainStringCode/genericRetainStringCode/g' -e 's/arm64CopyStructCode/genericCopyStructCode/g' -e 's/arm64RetainCollectionCode/genericRetainCollectionCode/g' -e 's/arm64RetainInterfaceCode/genericRetainInterfaceCode/g' -e 's/arm64RetainClassCode/genericRetainClassCode/g' -e 's/arm64ReleaseInterfaceMatchCode/genericReleaseInterfaceMatchCode/g' -e 's/arm64ReleaseReferenceCode/genericReleaseReferenceCode/g' "$root/mehc/arm64_raw_memory.meh" > "$tmp/unit/raw_ownership.meh"
cp "$root/tests/toolchain/fixtures/arm64_raw_generic_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64OwnStringCode/queryOwnStringCode/g' -e 's/arm64ReleaseStringTemporaryCode/queryReleaseTemporaryCode/g' "$root/mehc/arm64_string_operand_code.meh" > "$tmp/unit/string_operands.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ListTypeFor/queryListTypeFor/g' -e 's/arm64ReleaseCollectionTemporaryCode/queryReleaseTemporaryCode/g' "$root/mehc/arm64_collection_query_code.meh" > "$tmp/unit/collection_queries.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ReleaseCollectionTemporaryCode/queryReleaseTemporaryCode/g' -e 's/compiler.FnSig/TestSignature/g' -e 's/new compiler.SType(compiler.TK.Str, 0, "")/castType(TK.Str, 0)/g' -e 's/arm64RegisterCallResultRootsCode/queryRegisterResultRoots/g' -e 's/arm64DeactivateCallArgumentRootCode/queryDeactivateArgumentRoot/g' "$root/mehc/arm64_string_conversion_code.meh" > "$tmp/unit/string_conversions.meh"
cp "$root/tests/toolchain/fixtures/arm64_string_query_code_unit.meh" "$tmp/unit/"
sed -i '' 's/arm64ReleaseCollectionCode/queryReleaseCollectionCode/g' "$tmp/unit/string_conversions.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ExpressionCode/accumulatorValue/g' "$root/mehc/arm64_string_accumulator_code.meh" > "$tmp/unit/accumulator.meh"
sed -n '/^fn arm64StringName(/,/^}/p' "$root/mehc/arm64_string_accumulators.meh" >> "$tmp/unit/accumulator.meh"
cp "$root/tests/toolchain/fixtures/arm64_accumulator_code_unit.meh" "$tmp/unit/"

sed -e '/^@inc compiler$/d' -e 's/new compiler.SType(compiler.TK.UInt, 8, "")/castType(TK.UInt, 8)/g' "$root/mehc/arm64_string_index_code.meh" > "$tmp/unit/string_index.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_special_float.meh" > "$tmp/unit/special_float.meh"
cp "$root/tests/toolchain/fixtures/arm64_string_index_code_unit.meh" "$tmp/unit/"
printf '@mod mehc\n@inc arm64\n' > "$tmp/unit/take_field.meh"
sed -n '/^fn arm64TakeFieldCode(/,/^}/p' "$root/mehc/arm64_ownership_value_code.meh" | sed -e 's/arm64ClassInfo/takeFieldInfo/g' -e 's/arm64ClassFieldOffset/takeFieldOffset/g' -e 's/arm64ClassField(/takeFieldIndex(/g' -e 's/arm64StorageSize/takeFieldWidth/g' >> "$tmp/unit/take_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_take_field_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_crc_code.meh" > "$tmp/unit/crc.meh"
printf '@mod mehc\n@inc arm64\n' > "$tmp/unit/sync.meh"
sed -n '/^fn arm64SyncNewCode(/,/^}/p; /^fn arm64SyncCallCode(/,/^}/p' "$root/mehc/arm64_synchronisation.meh" | sed 's/new compiler.SType(compiler.TK.Bool, 0, "")/castType(TK.Bool, 0)/g' >> "$tmp/unit/sync.meh"
cp "$root/tests/toolchain/fixtures/arm64_crc_sync_code_unit.meh" "$tmp/unit/"
printf '@mod mehc\n@inc arm64\n' > "$tmp/unit/buffer_values.meh"
sed -n '/^fn arm64BufferResult(/,/^}/p' "$root/mehc/arm64_buffers.meh" | sed -e 's/new compiler.SType(compiler.TK.List, 0, "list:uint8")/lifetimeType(TK.List, "list:uint8")/g' -e 's/new compiler.SType(compiler.TK.Int, 64, "")/castType(TK.Int, 64)/g' -e 's/new compiler.SType(compiler.TK.Invalid, 0, "")/castType(TK.Invalid, 0)/g' >> "$tmp/unit/buffer_values.meh"
sed -n '/^fn arm64BufferNewCode(/,/^}/p; /^fn arm64BufferCallCode(/,/^}/p' "$root/mehc/arm64_buffers.meh" | sed -e 's/arm64ListType/bufferListType/g' -e 's/arm64ListElement/bufferListElement/g' -e 's/arm64ReleaseCollectionTemporaryCode/bufferTemporaryCode/g' >> "$tmp/unit/buffer_values.meh"
printf '@mod mehc\n@inc arm64\n' > "$tmp/unit/set_new.meh"
sed -n '/^fn arm64SetNewCode(/,/^}/p' "$root/mehc/arm64_set_value_code.meh" | sed -e 's/arm64SetSupported/setValueSupported/g' -e 's/arm64SetElement/setValueElement/g' -e 's/arm64CollectionCallback/setValueCallback/g' >> "$tmp/unit/set_new.meh"
cp "$root/tests/toolchain/fixtures/arm64_collection_value_code_unit.meh" "$tmp/unit/"




sed -e '/^@inc compiler$/d' -e 's/arm64PairTupleLayout/mapReadPairLayout/g' -e 's/arm64WideTupleWords/mapReadWideWords/g' "$root/mehc/arm64_map_tuple_read_code.meh" > "$tmp/unit/map_tuple_read.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64MapReadOwned/mapReadMockOwned/g' -e 's/arm64ReleaseCollectionCode/mapReadMockRelease/g' -e 's/arm64WideTupleWords/mapReadWideWords/g' "$root/mehc/arm64_map_read_lifetime_code.meh" | sed '/^fn arm64OwnMapReadResultCode(/,$d' > "$tmp/unit/map_read_cleanup.meh"
cp "$root/tests/toolchain/fixtures/arm64_map_tuple_read_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64MapKeyFor/mapNewKey/g' -e 's/arm64MapValueFor/mapNewValue/g' -e 's/arm64MapStorageType/mapNewSupported/g' -e 's/arm64MapElementSize/mapNewSize/g' -e 's/arm64MapTupleUnsupportedError/mapNewTupleError/g' -e 's/arm64InterfaceReferenceType/mapNewInterface/g' -e 's/arm64ManagedPairTuple/mapNewPair/g' -e 's/arm64ManagedWideTuple/mapNewWide/g' -e 's/arm64MapTupleSlotCallback/mapNewTupleCallback/g' -e 's/arm64SyncType/mapNewSync/g' -e 's/arm64CollectionReleasable/mapNewCollection/g' -e 's/arm64ClassReleasable/mapNewClass/g' -e 's/arm64PlainStructType/mapNewStruct/g' -e 's/arm64ChannelFieldsReleasable/mapNewChannel/g' -e 's/arm64CollectionCallback/mapNewCallback/g' "$root/mehc/arm64_map_new_code.meh" > "$tmp/unit/map_new.meh"
cp "$root/tests/toolchain/fixtures/arm64_map_new_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_checked_arithmetic.meh" > "$tmp/unit/checked_arithmetic.meh"
printf '@mod mehc\n@inc arm64\n' > "$tmp/unit/nil_guard.meh"
sed -n '/^fn arm64NilGuardCode(/,/^}/p' "$root/mehc/arm64_nil_guard_code.meh" >> "$tmp/unit/nil_guard.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_constant_division.meh" > "$tmp/unit/constant_division.meh"
cp "$root/mehc/arm64_binary_instructions.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_binary_code.meh" > "$tmp/unit/binary.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_integer_compound_code.meh" > "$tmp/unit/integer_compound.meh"
sed -n '/^fn arm64CachedScalarExpression(/,/^}/p' "$root/mehc/arm64_scalar_cache.meh" >> "$tmp/unit/integer_compound.meh"
cp "$root/tests/toolchain/fixtures/arm64_integer_compound_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_neon_code.meh" "$root/tests/toolchain/fixtures/arm64_neon_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/compiler.FnSig/TestSignature/g' -e 's/Arm64CABIArguments/BufferTestArguments/g' -e 's/new compiler.SType(compiler.TK.UInt, 64, "")/castType(TK.UInt, 64)/g' -e 's/arm64CExternResultFieldOffset/bufferTestFieldOffset/g' -e 's/arm64CResultCode/bufferTestWrap/g' -e 's/arm64CRecordSupported/argumentRecordSupported/g' -e 's/arm64CExternTuplePrivateOffset/bufferTestPrivateOffset/g' -e 's/arm64CResultAcquired/bufferTestAcquired/g' "$root/mehc/arm64_multi_result_buffer_code.meh" > "$tmp/unit/multi_result_buffer.meh"
cp "$root/tests/toolchain/fixtures/arm64_multi_result_buffer_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/compiler.FnSig/TestSignature/g' "$root/mehc/arm64_function_setup_code.meh" > "$tmp/unit/function_setup.meh"
sed -n '/^fn arm64IndirectResults(/,/^}/p' "$root/mehc/arm64_backend_layout.meh" >> "$tmp/unit/function_setup.meh"
sed -n '/^fn arm64ParameterName(/,/^}/p' "$root/mehc/arm64_function_prepare.meh" >> "$tmp/unit/function_setup.meh"
sed -n '/^fn ParameterBindingName(/,/^}/p' "$root/mehc/compiler/parameter_bindings.meh" >> "$tmp/unit/function_setup.meh"
sed -n '/^fn arm64OwnReassignedStructParametersCode(/,/^}/p' "$root/mehc/arm64_struct_parameters.meh" | sed -e 's/compiler.FnSig/TestSignature/g' -e 's/IrAssignsParameter/setupAssigns/g' -e 's/arm64CopyStructCode/setupCopy/g' -e 's/arm64StoreReferenceSlotCode/setupStore/g' >> "$tmp/unit/function_setup.meh"
cp "$root/tests/toolchain/fixtures/arm64_function_setup_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_machine.meh" "$root/mehc/arm64_machine_effects.meh" "$root/mehc/arm64_machine_code.meh" "$root/mehc/arm64_machine_frames.meh" "$root/mehc/arm64_code_queries.meh" "$root/mehc/arm64_machine_function.meh" "$root/mehc/arm64_machine_cfg.meh" "$root/mehc/arm64_machine_colour.meh" "$root/mehc/arm64_machine_rewrite.meh" "$root/tests/toolchain/fixtures/arm64_machine_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_cfg_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_colour_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_rewrite_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_frames_reference.meh" "$root/tests/toolchain/fixtures/arm64_machine_code_unit.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/arm64_allocation_code_unit.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/arm64_arithmetic_copy_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64Symbol(/scratchHomeSymbol(/g' "$root/mehc/arm64_scalar_stack_homes.meh" > "$tmp/unit/scalar_stack_homes.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_machine_locals.meh" > "$tmp/unit/machine_locals.meh"
cp "$root/mehc/arm64_register_copies.meh" "$tmp/unit/"
cp "$root/mehc/arm64_generated_functions.meh" "$root/mehc/arm64_cleanup_callbacks_code.meh" "$root/tests/toolchain/fixtures/arm64_generated_callbacks_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_equality_instructions.meh" "$root/mehc/arm64_union_equality_code.meh" "$root/tests/toolchain/fixtures/arm64_equality_reference.meh" "$root/tests/toolchain/fixtures/arm64_equality_code_unit.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/arm64_dealloc_reference.meh" "$root/tests/toolchain/fixtures/arm64_dealloc_code_unit.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/arm64_record_helper_reference.meh" "$root/tests/toolchain/fixtures/arm64_record_helper_unit.meh" "$tmp/unit/"
cp "$root/tests/toolchain/fixtures/arm64_global_defaults_reference.meh" "$root/tests/toolchain/fixtures/arm64_global_defaults_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/Arm64State/DefaultsState/g' -e 's/arm64ListTypeFor/defaultsList/g' -e 's/arm64PlainStructType/defaultsRecord/g' -e 's/arm64ListEmptyCode/defaultsListCode/g' -e 's/arm64ZeroStructCode/defaultsZeroCode/g' -e 's/arm64GlobalStoreCode/defaultsStoreCode/g' -e 's/arm64Symbol(/defaultsSymbol(/g' "$root/mehc/arm64_global_defaults_code.meh" > "$tmp/unit/global_defaults.meh"
for record_source in arm64_record_copy_code.meh arm64_record_zero_code.meh arm64_variant_ownership.meh; do
	sed -e '/^@inc compiler$/d' -e 's/StructInfo/DeallocInfo/g' -e 's/arm64WeakField/deallocWeak/g' -e 's/arm64ClassFieldOffset/deallocOffset/g' -e 's/arm64ScalarVariant/deallocScalar/g' -e 's/arm64PlainStructType/deallocRecord/g' -e 's/arm64StructName/copyRecordName/g' -e 's/arm64StructZeroSymbol/copyZeroSymbol/g' -e 's/arm64StructFieldCopyCode/copyFieldOperation/g' -e 's/arm64StringValueCode/copyZeroStringCode/g' -e 's/arm64VariantStride/deallocStride/g' -e 's/_mehfn.runtimeRawAlloc/_copy_alloc/g' -e 's/_mehfn.weakStore/_copy_weak_store/g' -e 's/___tsan_read/_copy_read/g' -e 's/___tsan_write/_copy_write/g' \
		"$root/mehc/$record_source" | sed 's/arm64SetNewCode/copyZeroSetCode/g' > "$tmp/unit/$record_source"
done
for dealloc_source in arm64_dealloc_code.meh arm64_variant_release_code.meh arm64_teardown_field_code.meh; do
	sed -e '/^@inc compiler$/d' -e 's/StructInfo/DeallocInfo/g' -e 's/arm64ReleaseTeardownTupleFieldCode/deallocTeardownFieldCode/g' -e 's/arm64ReleaseReferenceCode/deallocReferenceCode/g' -e 's/arm64WeakField/deallocWeak/g' -e 's/arm64ClassFieldOffset/deallocOffset/g' -e 's/arm64ScalarVariant/deallocScalar/g' -e 's/arm64ManagedPairTuple/deallocPair/g' -e 's/arm64ManagedWideTuple/deallocWide/g' -e 's/arm64CaptureTupleType/deallocCapture/g' -e 's/arm64CollectionReleasable/deallocCollection/g' -e 's/arm64ClassReleasable/deallocClassManaged/g' -e 's/arm64InterfaceReferenceType/deallocInterface/g' -e 's/arm64PlainStructType/deallocRecord/g' -e 's/arm64CollectionType/deallocCollectionType/g' -e 's/arm64ClassType/deallocClass/g' -e 's/arm64StringType/deallocString/g' -e 's/arm64ReleaseCollection/deallocReleaseCollection/g' -e 's/arm64ReleaseClass/deallocReleaseClass/g' -e 's/arm64ReleaseStruct/deallocReleaseRecord/g' -e 's/arm64ReleaseInterfaceMatch/deallocReleaseInterface/g' -e 's/arm64ReleasePairTuple/deallocReleasePair/g' -e 's/arm64ReleaseTupleObjectField/deallocReleaseWide/g' -e 's/arm64VariantStride/deallocStride/g' -e 's/_mehfn.strRelease/_dealloc_string/g' -e 's/_mehfn.weakClear/_dealloc_weak_clear/g' -e 's/_mehfn.weakNil/_dealloc_weak_nil/g' -e 's/_mehfn.runtimeRawFree/_dealloc_raw_free/g' \
		"$root/mehc/$dealloc_source" > "$tmp/unit/$dealloc_source"
done
for equality_source in arm64_record_equality_code.meh arm64_variant_equality.meh; do
	sed -e '/^@inc compiler$/d' -e 's/StructInfo/EqualityInfo/g' \
		-e 's/arm64ScalarVariant/equalityScalar/g' -e 's/arm64VariantStride/equalityStride/g' \
		-e 's/arm64ClassFieldOffset/equalityOffset/g' -e 's/arm64StorageSize/equalityWidth/g' \
		-e 's/arm64PlainStructType/equalityRecord/g' -e 's/arm64StructEqualsSymbol/equalitySymbol/g' \
		-e 's/arm64StructName/equalityName/g' -e 's/_mehfn.strCmp/_equal_stringcmp/g' \
		"$root/mehc/$equality_source" > "$tmp/unit/$equality_source"
done
cp "$root/mehc/arm64_loop_cache_queries.meh" "$root/tests/toolchain/fixtures/arm64_loop_cache_reference.meh" "$root/tests/toolchain/fixtures/arm64_loop_cache_code_unit.meh" "$tmp/unit/"
sed -n '/^fn arm64ResolveFunctionExits(/,/^}/p' "$root/mehc/arm64_frame_output.meh" >> "$tmp/unit/arm64_machine_function.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64IntegerLocalCode/arithmeticLocalCode/g' "$root/mehc/arm64_multiply_add_code.meh" > "$tmp/unit/multiply_add.meh"
cp "$root/tests/toolchain/fixtures/arm64_arithmetic_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ClassInfo/constructionInfo/g' -e 's/arm64ClassSize/constructionSize/g' -e 's/arm64ClassFieldOffset/constructionOffset/g' -e 's/arm64StorageSize/constructionWidth/g' -e 's/arm64PlainStructType/constructionPlain/g' -e 's/arm64ZeroStructCode/constructionZero/g' -e 's/arm64StringValueCode/constructionString/g' -e 's/arm64ClassInitCallCode/constructionInit/g' -e 's/arm64ConstructorSignature/constructionSignature/g' -e 's/arm64ClassName/constructionName/g' -e 's/_mehfn.classAlloc/_construct_alloc/g' "$root/mehc/arm64_class_new_code.meh" > "$tmp/unit/class_new.meh"
sed -e '/^@inc compiler$/d' -e 's/StructInfo/ConstructionInfo/g' -e 's/new compiler.SType(compiler.TK.Struct, 0, n.parts\[0\].text)/constructionType(TK.Struct, 0, n.parts[0].text)/g' -e 's/arm64PlainStructType/constructionPlain/g' -e 's/arm64ZeroStructCode/constructionZero/g' -e 's/arm64InterfaceReferenceType/constructionInterface/g' -e 's/arm64InterfaceValueCode/constructionInterfaceValue/g' -e 's/arm64OwnInterfaceCode/constructionOwnInterface/g' -e 's/arm64ListLiteralCode/constructionList/g' -e 's/arm64OwnStringCode/constructionOwnString/g' -e 's/arm64OwnCollectionCode/constructionOwnList/g' -e 's/arm64OwnClassCode/constructionOwnClass/g' -e 's/arm64VariantStride/constructionStride/g' -e 's/arm64ClassSize/constructionSize/g' -e 's/_mehfn.runtimeRawAlloc/_construct_alloc/g' "$root/mehc/arm64_variant_constructor_code.meh" > "$tmp/unit/variant_constructor.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64UseStructEquals/constructionUseEquals/g' -e 's/arm64OwnStructCode/constructionOwnRecord/g' -e 's/arm64StructEqualsSymbol/constructionEqualsSymbol/g' -e 's/arm64StructName/constructionName/g' -e 's/arm64OwnedStruct/constructionOwned/g' -e 's/arm64ReleaseStructCode/constructionDrop/g' "$root/mehc/arm64_struct_comparison_code.meh" > "$tmp/unit/struct_comparison.meh"
sed -e '/^@inc compiler$/d' -e 's/UnionInlineRecordFieldOffset/constructionInlineOffset/g' -e 's/arm64ZeroStructCode/constructionZero/g' -e 's/arm64ClassInfo/constructionInfo/g' -e 's/arm64ClassFieldOffset/constructionOffset/g' -e 's/arm64TsanReadCode/constructionRead/g' "$root/mehc/arm64_union_field_code.meh" > "$tmp/unit/union_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_construction_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64StringType/bindingString/g' -e 's/arm64MapType/bindingMap/g' -e 's/arm64SetType/bindingSet/g' -e 's/arm64CollectionType/bindingCollection/g' -e 's/arm64ClassType/bindingClass/g' -e 's/arm64InterfaceReferenceType/bindingInterface/g' -e 's/arm64PlainStructType/bindingRecord/g' -e 's/arm64StructCopySymbol/bindingCopySymbol/g' -e 's/arm64StructName/bindingName/g' -e 's/_mehfn.strRetain/_binding_string/g' -e 's/_mehfn.mapRetain/_binding_map/g' -e 's/_mehfn.setRetain/_binding_set/g' -e 's/_mehfn.listRetain/_binding_list/g' -e 's/_mehfn.retain/_binding_class/g' "$root/mehc/arm64_field_copy_code.meh" > "$tmp/unit/variant_binding.meh"
cp "$root/tests/toolchain/fixtures/arm64_variant_binding_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/UnionInlineRecordNestedSupported/literalNested/g' -e 's/arm64StoreWeakClassFieldCode/literalWeakStore/g' -e 's/UnionInlineRecordFieldOffset/literalInlineOffset/g' -e 's/arm64InterfaceReferenceType/constructionInterface/g' -e 's/arm64InterfaceValueCode/literalInterfaceValue/g' -e 's/arm64TsanWriteFieldCode/literalWrite/g' -e 's/arm64ReleaseStructCode/constructionDrop/g' -e 's/arm64OwnCollectionCode/constructionOwnList/g' -e 's/arm64OwnInterfaceCode/constructionOwnInterface/g' -e 's/arm64ClassFieldOffset/literalOffset/g' -e 's/UnionInlineRecordSize/literalInlineSize/g' -e 's/arm64PlainStructType/constructionPlain/g' -e 's/arm64ListLiteralCode/literalList/g' -e 's/arm64UnionRecordArm/literalArm/g' -e 's/arm64ZeroStructCode/constructionZero/g' -e 's/arm64OwnStructCode/literalOwnRecord/g' -e 's/arm64OwnStringCode/constructionOwnString/g' -e 's/arm64OwnClassCode/constructionOwnClass/g' -e 's/arm64TsanReadCode/constructionRead/g' -e 's/UnionInlineRecord/literalInline/g' -e 's/arm64OwnedStruct/constructionOwned/g' -e 's/arm64StorageSize/constructionWidth/g' -e 's/arm64ClassField/literalField/g' -e 's/arm64ClassInfo/literalInfo/g' -e 's/arm64WeakField/literalWeak/g' -e 's/arm64CanAssign/literalCanAssign/g' -e 's/StructInfo/LiteralInfo/g' "$root/mehc/arm64_union_store_code.meh" > "$tmp/unit/union_store.meh"
sed -e '/^@inc compiler$/d' -e 's/UnionInlineRecordNestedSupported/literalNested/g' -e 's/arm64StoreWeakClassFieldCode/literalWeakStore/g' -e 's/UnionInlineRecordFieldOffset/literalInlineOffset/g' -e 's/arm64InterfaceReferenceType/constructionInterface/g' -e 's/arm64InterfaceValueCode/literalInterfaceValue/g' -e 's/arm64TsanWriteFieldCode/literalWrite/g' -e 's/arm64ReleaseStructCode/constructionDrop/g' -e 's/arm64OwnCollectionCode/constructionOwnList/g' -e 's/arm64OwnInterfaceCode/constructionOwnInterface/g' -e 's/arm64ClassFieldOffset/literalOffset/g' -e 's/UnionInlineRecordSize/literalInlineSize/g' -e 's/arm64PlainStructType/constructionPlain/g' -e 's/arm64ListLiteralCode/literalList/g' -e 's/arm64UnionRecordArm/literalArm/g' -e 's/arm64ZeroStructCode/constructionZero/g' -e 's/arm64OwnStructCode/literalOwnRecord/g' -e 's/arm64OwnStringCode/constructionOwnString/g' -e 's/arm64OwnClassCode/constructionOwnClass/g' -e 's/arm64TsanReadCode/constructionRead/g' -e 's/UnionInlineRecord/literalInline/g' -e 's/arm64OwnedStruct/constructionOwned/g' -e 's/arm64StorageSize/constructionWidth/g' -e 's/arm64ClassField/literalField/g' -e 's/arm64ClassInfo/literalInfo/g' -e 's/arm64WeakField/literalWeak/g' -e 's/arm64CanAssign/literalCanAssign/g' -e 's/StructInfo/LiteralInfo/g' -e 's/arm64StoreUnionRecordCode/literalInlineStore/g' "$root/mehc/arm64_struct_literal_code.meh" > "$tmp/unit/record_literal.meh"
cp "$root/tests/toolchain/fixtures/arm64_record_literal_code_unit.meh" "$root/tests/toolchain/fixtures/arm64_union_store_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' \
	-e 's/new compiler.SType(compiler.TK.Str, 0, "")/castType(TK.Str, 0)/g' \
	-e 's/arm64RootStringOperandCode/fmtRootString/g' -e 's/arm64OwnStringCode/fmtOwnString/g' \
	-e 's/arm64OwnCollectionCode/fmtOwnCollection/g' -e 's/arm64ReleaseCollectionCode/fmtReleaseCollection/g' \
	-e 's/arm64StringValueCode/fmtDescriptor/g' -e 's/arm64ListElementFor/fmtElement/g' \
	-e 's/_mehfn\.runtimeRawAlloc/_fmt_alloc/g' -e 's/_mehfn\.listNew/_fmt_list_new/g' \
	-e 's/_mehfn\.listRetain/_fmt_list_retain/g' -e 's/_mehfn\.listRelease/_fmt_list_release/g' \
	-e 's/_mehfn\.fmtDestinationAnsi/_fmt_destination/g' -e 's/_mehfn\.fmtRender/_fmt_render/g' \
	-e 's/_mehfn\.strRelease/_fmt_string_release/g' "$root/mehc/arm64_format_code.meh" > "$tmp/unit/format_code.meh"
sed -n '/^fn arm64FormatKind(/,/^}/p' "$root/mehc/arm64_format.meh" | sed 's/arm64ListTypeFor/fmtListType/g' >> "$tmp/unit/format_code.meh"
sed -n '/^fn arm64RootStringOperandCode(/,/^}/p' "$root/mehc/arm64_string_operand_code.meh" | sed -e 's/arm64RootStringOperandCode/fmtRootString/g' -e 's/arm64OwnStringCode/fmtOwnString/g' >> "$tmp/unit/format_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_format_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ReleaseStringTemporaryCode/printTemporaryCode/g' -e 's/arm64FormatCallCode/printRenderCode/g' -e 's/arm64OutputNeedsRenderer/printNeedsRenderer/g' -e 's/DecodeString/printDecodeString/g' "$root/mehc/arm64_print_code.meh" > "$tmp/unit/print_code.meh"
sed -n '/^fn arm64UnescapePercent(/,/^}/p' "$root/mehc/arm64_backend_object.meh" >> "$tmp/unit/print_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_print_code_unit.meh" "$tmp/unit/"
sed -e 's/arm64MatchComparisonCode/matchExpressionValue/g' -e '/^@inc compiler$/d' -e 's/arm64VariantBindingCopyCode/matchBinding/g' -e 's/arm64StoreInterfaceSlotCode/matchPairStore/g' -e 's/arm64ResultMatchAssignment/matchAssignment/g' -e 's/arm64StoreStringSlotCode/matchStore/g' -e 's/arm64RetainInterfaceCode/matchRetainPair/g' -e 's/arm64InterfaceValueCode/matchInterfaceValue/g' -e 's/arm64InterfaceItabName/matchItab/g' -e 's/arm64ScopeCleanupCode/matchCleanup/g' -e 's/arm64RetainClassCode/matchRetainClass/g' -e 's/arm64EmitStatements/matchStatements/g' -e 's/arm64ExpressionCode/matchExpressionValue/g' -e 's/arm64EmitBlockScope/matchBlock/g' -e 's/arm64InterfaceName/matchInterfaceName/g' -e 's/arm64OwnClassCode/constructionOwnClass/g' -e 's/arm64OwnCollectionCode/constructionOwnList/g' -e 's/arm64OwnStringCode/constructionOwnString/g' -e 's/arm64VariantStride/constructionStride/g' -e 's/arm64CallSignature/matchSignature/g' -e 's/arm64OwnStructCode/constructionOwnRecord/g' -e 's/arm64ClassInfo/matchInfo/g' -e 's/arm64Label(/matchLabel(/g' -e 's/StructInfo/MatchLayout/g' -e 's/arm64Slot/matchSlot/g' -e 's/new syntax.Node(syntax.N.Name)/new Node; subject.kind = N.Name/g' -e 's/new syntax.Node(syntax.N.Binary)/new Node; comparison.kind = N.Binary/g' "$root/mehc/arm64_match_statement_code.meh" > "$tmp/unit/match_statement.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64VariantBindingCopyCode/matchBinding/g' -e 's/arm64StoreInterfaceSlotCode/matchPairStore/g' -e 's/arm64ResultMatchAssignment/matchAssignment/g' -e 's/arm64StoreStringSlotCode/matchStore/g' -e 's/arm64RetainInterfaceCode/matchRetainPair/g' -e 's/arm64InterfaceValueCode/matchInterfaceValue/g' -e 's/arm64InterfaceItabName/matchItab/g' -e 's/arm64ScopeCleanupCode/matchCleanup/g' -e 's/arm64RetainClassCode/matchRetainClass/g' -e 's/arm64EmitStatements/matchStatements/g' -e 's/arm64ExpressionCode/matchExpressionValue/g' -e 's/arm64EmitBlockScope/matchBlock/g' -e 's/arm64InterfaceName/matchInterfaceName/g' -e 's/arm64OwnStringCode/constructionOwnString/g' -e 's/arm64VariantStride/constructionStride/g' -e 's/arm64CallSignature/matchSignature/g' -e 's/arm64OwnStructCode/constructionOwnRecord/g' -e 's/arm64ClassInfo/matchInfo/g' -e 's/arm64Label(/matchLabel(/g' -e 's/StructInfo/MatchLayout/g' -e 's/arm64Slot/matchSlot/g' -e 's/new syntax.Node(syntax.N.Name)/new Node; subject.kind = N.Name/g' -e 's/new syntax.Node(syntax.N.Binary)/new Node; comparison.kind = N.Binary/g' "$root/mehc/arm64_variant_match_code.meh" > "$tmp/unit/variant_match.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64VariantBindingCopyCode/matchBinding/g' -e 's/arm64StoreInterfaceSlotCode/matchPairStore/g' -e 's/arm64ResultMatchAssignment/matchAssignment/g' -e 's/arm64StoreStringSlotCode/matchStore/g' -e 's/arm64RetainInterfaceCode/matchRetainPair/g' -e 's/arm64InterfaceValueCode/matchInterfaceValue/g' -e 's/arm64InterfaceItabName/matchItab/g' -e 's/arm64ScopeCleanupCode/matchCleanup/g' -e 's/arm64RetainClassCode/matchRetainClass/g' -e 's/arm64EmitStatements/matchStatements/g' -e 's/arm64ExpressionCode/matchExpressionValue/g' -e 's/arm64EmitBlockScope/matchBlock/g' -e 's/arm64InterfaceName/matchInterfaceName/g' -e 's/arm64OwnStringCode/constructionOwnString/g' -e 's/arm64VariantStride/constructionStride/g' -e 's/arm64CallSignature/matchSignature/g' -e 's/arm64OwnStructCode/constructionOwnRecord/g' -e 's/arm64ClassInfo/matchInfo/g' -e 's/arm64Label(/matchLabel(/g' -e 's/StructInfo/MatchLayout/g' -e 's/arm64Slot/matchSlot/g' -e 's/new syntax.Node(syntax.N.Name)/new Node; subject.kind = N.Name/g' -e 's/new syntax.Node(syntax.N.Binary)/new Node; comparison.kind = N.Binary/g' "$root/mehc/arm64_interface_match_code.meh" > "$tmp/unit/interface_match.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64EmitResultMatch/matchCapture/g' -e 's/arm64EmitValueMatch/matchCapture/g' -e 's/arm64IsResultMatch/matchResult/g' -e 's/arm64ClearStringSlotCode/matchClear/g' -e 's/arm64Slot/matchSlot/g' "$root/mehc/arm64_match_expression_code.meh" > "$tmp/unit/match_expression.meh"
sed -n '/^fn arm64PushMatchSubjectCleanup(/,/^}/p' "$root/mehc/arm64_scope_lifetimes.meh" >> "$tmp/unit/match_statement.meh"
cp "$root/tests/toolchain/fixtures/arm64_match_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ManagedChannelPairTuple/channelManagedPair/g' -e 's/arm64ManagedChannelWideTuple/channelManagedWide/g' -e 's/arm64ScalarChannelTuple/channelPair/g' -e 's/arm64WideChannelTuple/channelWide/g' -e 's/arm64ChannelElement(/channelElement(/g' -e 's/arm64StorageSize/channelSize/g' -e 's/arm64CollectionCallback/channelCallback/g' -e 's/arm64MapTupleSlotCallback/channelTupleCallback/g' -e 's/_mehfn\./_channel_/g' -e 's/_meh.channel.release_interface/_channel_interface_drop/g' "$root/mehc/arm64_channel_transfer_code.meh" > "$tmp/unit/channel_transfer.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ExpressionCode/channelOperand/g' -e 's/arm64CanPassArgument/channelCanPass/g' -e 's/arm64StoreWideTupleCode/channelWideStore/g' -e 's/arm64OwnWideTupleSlotCode/channelWideOwn/g' -e 's/arm64ManagedChannelWideTuple/channelManagedWide/g' -e 's/arm64StorageSize/channelSize/g' -e 's/_mehfn\./_channel_/g' "$root/mehc/arm64_channel_wide_code.meh" > "$tmp/unit/channel_wide.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ExpressionCode/channelOperand/g' -e 's/arm64CanPassArgument/channelCanPass/g' -e 's/arm64ChannelElementSupported/channelSupported/g' -e 's/arm64ChannelElement(/channelElement(/g' -e 's/arm64ChannelDiagnostic/channelDiagnostic/g' -e 's/arm64StorageSize/channelSize/g' -e 's/arm64InterfaceValueCode/channelInterface/g' -e 's/arm64OwnInterfaceCode/channelOwn/g' -e 's/arm64OwnStringCode/channelOwn/g' -e 's/arm64OwnCollectionCode/channelOwn/g' -e 's/arm64OwnClassCode/channelOwn/g' -e 's/arm64OwnStructCode/channelOwn/g' -e 's/arm64OwnPairTupleCode/channelPairOwn/g' -e 's/arm64PairTupleNormaliseCode/channelNormalise/g' -e 's/arm64NormaliseCode/channelNormalise/g' -e 's/arm64ManagedChannelPairTuple/channelManagedPair/g' -e 's/arm64ScalarChannelTuple/channelPair/g' -e 's/arm64WideChannelTuple/channelWide/g' -e 's/arm64GlobalKey/channelGlobalKey/g' -e 's/arm64TakeGlobalCode/channelTakeGlobal/g' -e 's/arm64Slot(/channelSlot(/g' -e 's/_mehfn\./_channel_/g' "$root/mehc/arm64_channel_operation_code.meh" > "$tmp/unit/channel_operation.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64Label(/channelDefaultLabel(/g' -e 's/arm64StringValueCode/channelDefaultString/g' -e 's/arm64ZeroStructCode/channelDefaultRecord/g' "$root/mehc/arm64_channel_defaults.meh" > "$tmp/unit/channel_defaults.meh"
cp "$root/tests/toolchain/fixtures/arm64_channel_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64InterfaceReferenceType/selectInterface/g' -e 's/arm64ManagedChannelPairTuple/channelManagedPair/g' -e 's/arm64ScalarChannelTuple/channelPair/g' -e 's/_mehfn\./_select_rt_/g' "$root/mehc/arm64_select_payload_code.meh" > "$tmp/unit/select_payload.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ChannelElement(/channelElement(/g' -e 's/arm64ExprType/selectType/g' -e 's/arm64Slot(/selectSlot(/g' -e 's/arm64InterfaceReferenceType/selectInterface/g' -e 's/arm64ManagedChannelPairTuple/channelManagedPair/g' -e 's/arm64ScalarChannelTuple/channelPair/g' -e 's/arm64ManagedChannelWideTuple/channelManagedWide/g' -e 's/arm64WideChannelTuple/channelWide/g' -e 's/arm64ManagedWideTuple/channelManagedWide/g' -e 's/arm64CollectionReleasable/selectCollection/g' -e 's/arm64ClassReleasable/selectClass/g' -e 's/arm64PlainStructType/selectRecord/g' -e 's/arm64StringType/selectString/g' -e 's/arm64ReleaseInterfaceMatchCode/selectDropInterface/g' -e 's/arm64ReleasePairTupleCode/selectDropPair/g' -e 's/arm64ReleaseWideTuplePointerCode/selectDropWide/g' -e 's/arm64ReleaseReferenceCode/selectDropReference/g' -e 's/arm64PairTupleNormaliseCode/selectPairNormalise/g' -e 's/arm64NormaliseCode/selectNormalise/g' -e 's/arm64StorePairTupleSlotCode/selectStorePair/g' -e 's/arm64StoreWideTupleCode/selectStoreWide/g' -e 's/arm64ReleaseTupleSlotCode/selectDropSlot/g' -e 's/arm64ClearStringSlotCode/selectClearSlot/g' -e 's/arm64EmitStatements/selectStatements/g' -e 's/_mehfn\./_select_rt_/g' "$root/mehc/arm64_select_cleanup_code.meh" > "$tmp/unit/select_cleanup.meh"
sed -n '/^fn arm64SelectAssignment(/,/^}/p; /^fn arm64SelectPayloadStride(/,/^}/p' "$root/mehc/arm64_select.meh" | sed -e 's/new syntax.Node(syntax.N.Name)/new Node; value.kind = N.Name/g' -e 's/new syntax.Node(syntax.N.Assign)/new Node; assignment.kind = N.Assign/g' -e 's/arm64StorageSize/selectSize/g' >> "$tmp/unit/select_cleanup.meh"
cp "$root/tests/toolchain/fixtures/arm64_select_code_unit.meh" "$tmp/unit/"

for producer in launch call cleanup spawn; do
	sed -e '/^@inc compiler$/d' -e 's/FnSig/CoroutineSignature/g' -e 's/arm64CoroutineWrapper(/coroWrapper(/g' -e 's/arm64CoroutineDiagnostic/coroDiagnostic/g' -e 's/arm64CoroutineArgumentPipeline/coroArgumentPipeline/g' -e 's/arm64FunctionInvokeCall/coroInvoke/g' -e 's/arm64InterfaceMethodIndex/coroMethodIndex/g' -e 's/arm64MethodKey/coroMethodKey/g' -e 's/arm64CallSignature/coroLookup/g' -e 's/arm64CExtern/coroExtern/g' -e 's/arm64ValueType/coroValueType/g' -e 's/arm64SupportedPairTuple/coroPair/g' -e 's/arm64ManagedPairTuple/coroManagedPair/g' -e 's/arm64ManagedWideTuple/coroManagedWide/g' -e 's/arm64WideTupleWords/coroWideWords/g' -e 's/arm64ABIWords/coroWords/g' -e 's/arm64CollectionReleasable/coroCollection/g' -e 's/arm64ClassReleasable/coroClass/g' -e 's/arm64CanPassArgument/coroCanPass/g' -e 's/arm64CopiesStructArgument/coroCopies/g' -e 's/arm64OwnedStruct/coroOwned/g' -e 's/arm64BorrowedTupleTemporaryArgument/coroTemporary/g' -e 's/arm64BorrowedWideParameter/coroBorrowed/g' -e 's/arm64BorrowedPairParameter/coroBorrowed/g' -e 's/arm64ConsumesStringParameter/coroConsumesString/g' -e 's/arm64ConsumesCollectionParameter/coroConsumes/g' -e 's/arm64ConsumesClassParameter/coroConsumes/g' -e 's/arm64ConsumesInterfaceParameter/coroConsumes/g' -e 's/arm64ConsumesStructParameter/coroConsumes/g' -e 's/arm64ReleasePairTupleCode/coroDropPair/g' -e 's/arm64ReleaseCollectionCode/coroDropCollection/g' -e 's/arm64ReleaseClassCode/coroDropClass/g' -e 's/arm64ReleaseInterfaceMatchCode/coroDropInterface/g' -e 's/arm64ReleaseStructCode/coroDropRecord/g' -e 's/arm64ExpressionCode/coroOperand/g' -e 's/arm64InterfaceValueCode/coroInterface/g' -e 's/arm64OwnInterfaceCode/coroOwn/g' -e 's/arm64OwnStringCode/coroOwn/g' -e 's/arm64OwnCollectionCode/coroOwn/g' -e 's/arm64OwnClassCode/coroOwn/g' -e 's/arm64OwnStructCode/coroOwn/g' -e 's/arm64OwnWideTupleSlotCode/coroOwnWide/g' -e 's/arm64StoreCallArgumentCode/coroStage/g' -e 's/arm64OwnershipValueCode/coroTake/g' -e 's/arm64NormaliseCode/coroNormalise/g' -e 's/plain = new syntax.Node(syntax.N.Call)/plain = new Node; plain.kind = N.Call/g' -e 's/transfer = new syntax.Node(syntax.N.Call)/transfer = new Node; transfer.kind = N.Call/g' -e 's/_mehfn\./_coro_/g' "$root/mehc/arm64_coroutine_${producer}_code.meh" > "$tmp/unit/coroutine_$producer.meh"
done
sed -n '/^fn arm64CoroutineCaptureOwned(/,/^}/p; /^fn arm64CoroutineCaptureOwners(/,/^}/p' "$root/mehc/arm64_coroutine_capture.meh" |
	sed -e 's/compiler.FnSig/CoroutineSignature/g' -e 's/arm64ManagedWideTuple/coroManagedWide/g' -e 's/arm64BorrowedWideParameter/coroBorrowed/g' -e 's/arm64ManagedPairTuple/coroManagedPair/g' -e 's/arm64CollectionReleasable/coroCollection/g' -e 's/arm64ClassReleasable/coroClass/g' -e 's/arm64ABIWords/coroWords/g' >> "$tmp/unit/coroutine_spawn.meh"
cp "$root/tests/toolchain/fixtures/arm64_coroutine_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64AnyBoxCode(/arm64TestAnyBoxCode(/g' -e 's/arm64InterfaceInfo/anyBoxInfo/g' -e 's/arm64InterfaceDescriptorSymbol/anyBoxDescriptor/g' -e 's/arm64Label(/anyBoxLabel(/g' -e 's/arm64AnyBoxType/anyBoxSupported/g' -e 's/arm64AnyTable(/anyBoxTable(/g' -e 's/arm64OwnershipBuiltin/anyBoxOwnership/g' -e 's/arm64StoreCallArgumentCode/anyBoxStage/g' -e 's/arm64OwnedString/anyBoxOwned/g' -e 's/arm64OwnClassCode/anyBoxOwn/g' -e 's/arm64OwnCollectionCode/anyBoxOwn/g' -e 's/arm64OwnStructCode/anyBoxOwn/g' -e 's/arm64OwnInterfaceCode/anyBoxOwn/g' -e 's/arm64MapElementSize/anyBoxSize/g' -e 's/arm64CollectionCallback/anyBoxDrop/g' -e 's/_mehfn\./_any_box_/g' -e 's/_mehany.releaseString/_any_box_releaseString/g' -e 's/_mehany.releaseSlot/_any_box_releaseSlot/g' "$root/mehc/arm64_any_box_code.meh" > "$tmp/unit/any_box.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64AnyMapReadCode/anyAssignRead/g' -e 's/arm64ResultAssignable/anyAssignCompatible/g' -e 's/arm64GlobalKey/anyAssignGlobalKey/g' -e 's/arm64GlobalValueType/anyAssignGlobalValue/g' -e 's/arm64GlobalDiagnostic/anyAssignGlobalDiagnostic/g' -e 's/arm64StoreOwnedGlobalCode/anyAssignGlobalStore/g' -e 's/arm64Slot(/anyAssignSlot(/g' -e 's/arm64ReleaseInterfaceMatchCode/anyAssignDropInterface/g' -e 's/arm64ReleaseClassCode/anyAssignDrop/g' -e 's/arm64ReleaseCollectionCode/anyAssignDrop/g' -e 's/arm64ReleaseStructCode/anyAssignDrop/g' -e 's/arm64StoreInterfaceSlotCode/anyAssignInterfaceStore/g' -e 's/arm64StoreStringSlotCode/anyAssignStore/g' -e 's/new compiler.SType(compiler.TK.Bool, 0, "")/castType(TK.Bool, 0)/g' -e 's/_mehfn\./_any_assign_/g' "$root/mehc/arm64_any_assignment_code.meh" > "$tmp/unit/any_assignment.meh"
cp "$root/tests/toolchain/fixtures/arm64_any_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ExpressionCode/parallelRangeValue/g' "$root/mehc/arm64_range_loop_code.meh" > "$tmp/unit/range_loop.meh"
sed -e 's/_mehfn\.strRelease/_parallel_helper_strRelease/g' -e 's/_mehfn\.release/_parallel_helper_release/g' -e 's/_mehany.releaseString/_parallel_any_releaseString/g' -e 's/_mehany.releaseSlot/_parallel_any_releaseSlot/g' -e 's/Lmehany.releaseDone/Lparallel_any_releaseDone/g' "$root/mehc/arm64_any_helpers.meh" > "$tmp/unit/any_helpers.meh"
sed -n '/^fn arm64AnySupportSections(/,/^}/p' "$root/mehc/arm64_any.meh" >> "$tmp/unit/any_helpers.meh"
cp "$root/tests/toolchain/fixtures/arm64_parallel_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64Slot(/mapIterSlot(/g' -e 's/arm64Label(/mapIterLabel(/g' -e 's/arm64ExpressionCode/mapIterSource/g' -e 's/arm64OwnCollectionCode/mapIterOwn/g' -e 's/arm64StoreStringSlotCode/mapIterStore/g' -e 's/arm64ClearStringSlotCode/mapIterClear/g' -e 's/arm64MapValueFor/mapIterValueType/g' -e 's/arm64SupportedPairTuple/mapIterPair/g' -e 's/arm64ManagedWideTuple/mapIterWide/g' -e 's/arm64RetainPairTupleCode/mapIterRetainPair/g' -e 's/arm64SecureTupleSlotCode/mapIterSecure/g' -e 's/arm64RetainStringCode/mapIterString/g' -e 's/arm64RetainCollectionCode/mapIterCollection/g' -e 's/arm64RetainClassCode/mapIterClass/g' -e 's/arm64RetainInterfaceCode/mapIterInterface/g' -e 's/arm64CopyStructCode/mapIterRecord/g' -e 's/arm64EmitCollectionLoopBody/mapIterBody/g' -e 's/_mehfn\.mapIter/_map_iter_mapIter/g' "$root/mehc/arm64_map_iteration_code.meh" > "$tmp/unit/map_iteration.meh"
cp "$root/tests/toolchain/fixtures/arm64_map_iteration_code_unit.meh" "$tmp/unit/"
for producer in arm64_list_iteration_code arm64_string_iteration_code arm64_channel_loops; do
	sed -e '/^@inc compiler$/d' -e 's/arm64ExprType/iterationType/g' -e 's/arm64ListElementFor/iterationElement/g' -e 's/arm64ChannelElement(/iterationElement(/g' -e 's/arm64Slot(/iterationSlot(/g' -e 's/arm64Label(/iterationLabel(/g' -e 's/arm64SetType/iterationSetType/g' -e 's/arm64EmitSetIteration/iterationSet/g' -e 's/arm64StringType/iterationString/g' -e 's/arm64CollectionType/iterationCollection/g' -e 's/arm64ClassType/iterationClass/g' -e 's/arm64PlainStructType/iterationRecord/g' -e 's/arm64InterfaceListElement/iterationInterface/g' -e 's/arm64InterfaceReferenceType/iterationInterface/g' -e 's/arm64IntegerType/iterationInteger/g' -e 's/arm64WideTupleWords/iterationWords/g' -e 's/arm64WideChannelTuple/channelWide/g' -e 's/arm64ManagedChannelPairTuple/channelManagedPair/g' -e 's/arm64ScalarChannelTuple/channelPair/g' -e 's/arm64ExpressionCode/iterationSource/g' -e 's/arm64OwnStringCode/iterationOwnString/g' -e 's/arm64OwnCollectionCode/iterationOwnCollection/g' -e 's/arm64StoreStringSlotCode/iterationStore/g' -e 's/arm64ClearStringSlotCode/iterationClear/g' -e 's/arm64NormaliseCode/iterationNormalise/g' -e 's/arm64PairTupleNormaliseCode/iterationPairNormalise/g' -e 's/arm64RetainStringCode/iterationRetainString/g' -e 's/arm64RetainCollectionCode/iterationRetainCollection/g' -e 's/arm64RetainClassCode/iterationRetainClass/g' -e 's/arm64CopyStructCode/iterationCopyStruct/g' -e 's/arm64RetainInterfaceCode/iterationRetainInterface/g' -e 's/arm64ChannelTransferAcquireElementCode/iterationAcquire/g' -e 's/arm64ChannelTransferReceiveCode/iterationReceive/g' -e 's/arm64EmitCollectionLoopBody/iterationBody/g' -e 's/_mehfn.strNextRune/_iteration_strNextRune/g' "$root/mehc/$producer.meh" > "$tmp/unit/$producer.meh"
done
sed -n '/^fn arm64ListLoopSource(/,/^}/p; /^fn arm64ListLoopValue(/,/^}/p' "$root/mehc/arm64_list_loops.meh" >> "$tmp/unit/arm64_list_iteration_code.meh"
sed -n '/^fn arm64StringLoopSource(/,/^}/p' "$root/mehc/arm64_string_loops.meh" >> "$tmp/unit/arm64_string_iteration_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_iteration_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ExprType/iterationType/g' -e 's/arm64SetElement/iterationElement/g' -e 's/arm64ExpressionCode/iterationSource/g' -e 's/arm64OwnCollectionCode/iterationOwnCollection/g' -e 's/arm64Slot(/iterationSlot(/g' -e 's/arm64Label(/iterationLabel(/g' -e 's/arm64StoreStringSlotCode/iterationStore/g' -e 's/arm64ClearStringSlotCode/iterationClear/g' -e 's/arm64NormaliseCode/iterationNormalise/g' -e 's/arm64StringType/iterationString/g' -e 's/arm64RetainStringCode/iterationRetainString/g' -e 's/arm64EmitCollectionLoopBody/iterationBody/g' -e 's/_mehfn.setIter/_set_iteration_next/g' "$root/mehc/arm64_set_iteration_code.meh" > "$tmp/unit/set_iteration.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64HasCoroutineScopes/poolScopeHasCoroutines/g' -e 's/arm64EmitStatements/poolScopeStatements/g' -e 's/_mehfn.poolBegin/_pool_scope_begin/g' -e 's/_mehfn.coroScopeFrame/_pool_scope_frame/g' -e 's/_mehfn.coroScopePush/_pool_scope_push/g' "$root/mehc/arm64_pool_scope_code.meh" > "$tmp/unit/pool_scope.meh"
sed -n '/^fn arm64PushScopeCleanup(/,/^}/p' "$root/mehc/arm64_scope_lifetimes.meh" >> "$tmp/unit/pool_scope.meh"
cp "$root/tests/toolchain/fixtures/arm64_set_pool_scope_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CoroutineBuiltin/discardBuiltin/g' -e 's/arm64CoroutineCallCode/discardCoroutine/g' -e 's/arm64FunctionInvokeCall/discardInvoke/g' -e 's/arm64ExprType/discardType/g' -e 's/arm64InterfaceInfo/discardInfo/g' -e 's/arm64InterfaceCallCode/discardInterface/g' -e 's/arm64MethodKey/discardMethod/g' -e 's/arm64ExpressionCode/discardExpr/g' -e 's/arm64DirectCallCode/discardDirect/g' -e 's/arm64ReleaseStringTemporaryCode/discardString/g' -e 's/arm64ReleaseCollectionTemporaryCode/discardCollection/g' -e 's/arm64ReleaseClassTemporaryCode/discardClass/g' -e 's/arm64ReleaseInterfaceTemporaryCode/discardPair/g' -e 's/new syntax.Node(syntax.N.Call)/new Node; call.kind = N.Call/g' -e '/^fn arm64EmitDiscardedCall(/,/^}/d' "$root/mehc/arm64_discard_call_code.meh" > "$tmp/unit/discard_call.meh"
# This reference model covers discarded value producers; the multi-result
# statement wrapper has real ownership/cancellation integration controls.
cp "$root/tests/toolchain/fixtures/arm64_discard_call_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ExprType/assignmentType/g' -e 's/arm64ManualOwnedTupleLocal/assignmentMove/g' -e 's/arm64ManualBorrowedPairParameter/assignmentBorrow/g' -e 's/arm64OwnPairTupleCode/assignmentOwnPair/g' -e 's/arm64ManagedTupleLane/assignmentManaged/g' -e 's/arm64ResolvedPairTupleElement/assignmentLane/g' -e 's/arm64ReleaseReferenceCode/assignmentDrop/g' -e 's/arm64TupleSourceLine/assignmentLine/g' -e 's/arm64ResultAssignable/assignmentCompatible/g' -e 's/arm64NormaliseCode/assignmentNormalise/g' -e 's/arm64ConvertResultCode/assignmentConvert/g' -e 's/arm64FloatLocalStoreCode/assignmentFloatStore/g' -e 's/arm64StoreStringSlotCode/assignmentStringStore/g' -e 's/arm64StoreReferenceSlotCode/assignmentReferenceStore/g' -e 's/arm64Slot(/assignmentSlot(/g' -e 's/arm64GlobalKey/assignmentKey/g' -e 's/arm64StoreOwnedGlobalCode/assignmentGlobalStore/g' -e 's/arm64LocalValueType/assignmentLocal/g' -e 's/arm64GlobalValueType/assignmentGlobal/g' -e 's/arm64ABIWords/assignmentWords/g' -e 's/arm64TypeKey/assignmentTypeKey/g' -e 's/arm64GlobalDiagnostic/assignmentDiagnostic/g' -e 's/arm64CanPassArgument/assignmentCanAssign/g' -e 's/arm64ExpressionCode/assignmentExpr/g' -e 's/arm64StoreCallArgumentCode/assignmentStage/g' -e 's/arm64StringType/assignmentString/g' -e 's/arm64CollectionType/assignmentCollection/g' -e 's/arm64ClassType/assignmentClass/g' -e 's/arm64PlainStructType/assignmentRecord/g' -e 's/arm64OwnStringCode/assignmentOwnString/g' -e 's/arm64OwnCollectionCode/assignmentOwnCollection/g' -e 's/arm64OwnClassCode/assignmentOwnClass/g' -e 's/arm64OwnStructCode/assignmentOwnStruct/g' -e 's/arm64ReleaseStringTemporaryCode/assignmentDropString/g' -e 's/arm64ReleaseCollectionTemporaryCode/assignmentDropCollection/g' -e 's/arm64ReleaseClassTemporaryCode/assignmentDropClass/g' -e 's/arm64DiscardCallCode/assignmentDiscard/g' "$root/mehc/arm64_multi_assignment_code.meh" > "$tmp/unit/multi_assignment.meh"
sed -n '/^fn arm64TuplePairMultiAssign(/,/^}/p' "$root/mehc/arm64_value_assignments.meh" | sed -e 's/arm64SupportedPairTuple/assignmentPair/g' -e 's/arm64ExprType/assignmentType/g' >> "$tmp/unit/multi_assignment.meh"
cp "$root/tests/toolchain/fixtures/arm64_multi_assignment_unit.meh" "$tmp/unit/"
printf '@mod mehc\n' > "$tmp/unit/assignment_dependencies.meh"
sed -n '/^fn arm64OrdinaryAssignmentType(/,/^}/p; /^fn arm64ValueAssignmentOffset(/,/^}/p; /^fn arm64OrdinaryLiteralAssignment(/,/^}/p; /^fn arm64AssignmentValues(/,/^}/p' "$root/mehc/arm64_value_assignments.meh" >> "$tmp/unit/assignment_dependencies.meh"
sed -i '' 's/arm64LocalValueType/assignmentLocal/g' "$tmp/unit/assignment_dependencies.meh"
sed -n '/^fn AssignmentValues(/,/^}/p' "$root/mehc/compiler/assignment_values.meh" >> "$tmp/unit/assignment_dependencies.meh"
sed -n '/^class Arm64CallTemporaryOwners$/,/^}/p; /^fn arm64ImplicitManualLocalType(/,/^}/p' "$root/mehc/arm64_string_lifetimes.meh" >> "$tmp/unit/assignment_dependencies.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64CCompilerOwnedResult/assignmentCResultOwned/g' "$root/mehc/arm64_value_assignment_owners.meh" > "$tmp/unit/assignment_owners.meh"
sed -i '' 's/arm64LocalOwnershipCode/assignmentLocalOwnership/g' "$tmp/unit/multi_assignment.meh"
sed -n '/^fn arm64AcquireCResultCode(/,/^}/p' "$root/mehc/arm64_c_call_cleanup_code.meh" >> "$tmp/unit/assignment_dependencies.meh"



sed '/^@inc compiler$/d' "$root/mehc/arm64_literal_code.meh" > "$tmp/unit/literals.meh"
cp "$root/mehc/arm64_data.meh" "$root/mehc/arm64_native_program.meh" "$root/tests/toolchain/fixtures/arm64_literal_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_float_code.meh" "$root/tests/toolchain/fixtures/arm64_float_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_float_expression_code.meh" > "$tmp/unit/float_expression.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_local_cache_code.meh" > "$tmp/unit/local_cache.meh"
cp "$root/tests/toolchain/fixtures/arm64_cache_transfer_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_local_initial_code.meh" > "$tmp/unit/local_initial.meh"
cp "$root/tests/toolchain/fixtures/arm64_local_initial_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_local_owner_code.meh" > "$tmp/unit/local_owner.meh"
cp "$root/tests/toolchain/fixtures/arm64_local_owner_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_pair_owner_code.meh" > "$tmp/unit/pair_owner.meh"
cp "$root/tests/toolchain/fixtures/arm64_pair_owner_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_reference_lifetime_code.meh" > "$tmp/unit/reference_lifetime.meh"
cp "$root/tests/toolchain/fixtures/arm64_reference_lifetime_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_slot_cleanup_code.meh" > "$tmp/unit/slot_cleanup.meh"
cp "$root/tests/toolchain/fixtures/arm64_slot_cleanup_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_scope_cleanup_code.meh" > "$tmp/unit/scope_cleanup.meh"
sed -n '/^class Arm64ScopeCleanup$/,/^}/p' "$root/mehc/arm64_scope_lifetimes.meh" >> "$tmp/unit/scope_cleanup.meh"
cp "$root/tests/toolchain/fixtures/arm64_scope_cleanup_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_ownership_code.meh" > "$tmp/unit/ownership.meh"
sed -e 's/^@mod compiler$/@mod mehc/' -e 's/syntax.StrHasPrefix/strings.HasPrefix/g' "$root/mehc/compiler/manual_storage.meh" > "$tmp/unit/manual_storage.meh"
cp "$root/tests/toolchain/fixtures/arm64_ownership_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_wide_tuple_code.meh" > "$tmp/unit/wide_tuple.meh"
cp "$root/tests/toolchain/fixtures/arm64_wide_tuple_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_call_argument_code.meh" > "$tmp/unit/call_argument.meh"
sed -e '/^@inc compiler$/d' -e 's/compiler.FnSig/TestSignature/g' -e 's/arm64BorrowedPairParameter/callHoldBorrowed/g' -e 's/arm64ManualTupleTakeSource/callHoldManual/g' -e 's/arm64StoreCallArgumentWithTransferCode/callHoldStore/g' -e 's/arm64InterfaceReferenceType/callHoldInterfaceType/g' -e 's/arm64MehABITransfersParameter/callHoldTransfers/g' -e 's/arm64CopiesStructArgument/callHoldCopies/g' -e 's/arm64InterfaceArgumentReference/callHoldReference/g' -e 's/arm64CollectionArgumentReference/callHoldCollection/g' -e 's/arm64OwnInterfaceCode/callHoldOwnInterface/g' -e 's/arm64OwnStructCode/callHoldOwnRecord/g' -e 's/arm64OwnCollectionCode/callHoldOwnCollection/g' "$root/mehc/arm64_call_argument_ownership_code.meh" > "$tmp/unit/call_argument_ownership.meh"
cp "$root/tests/toolchain/fixtures/arm64_call_argument_ownership_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_tuple_assignment_code.meh" > "$tmp/unit/tuple_assignment.meh"
sed -e '/^@inc compiler$/d' -e 's/^fn arm64PairTupleNormaliseCode(/fn arm64TestPairTupleNormaliseCode(/' "$root/mehc/arm64_pair_normalise_code.meh" > "$tmp/unit/pair_normalise.meh"
cp "$root/tests/toolchain/fixtures/arm64_call_argument_code_unit.meh" "$tmp/unit/"
# Preserve existing ownership-hook mocks while exercising the actual interface
# producer with independently controlled class/type lookup results.
sed -e '/^@inc compiler$/d' -e 's/arm64InterfaceValueCode/arm64TestInterfaceValueCode/g' -e 's/arm64FunctionObjectValueCode/arm64TestFunctionObjectValueCode/g' -e 's/arm64ClassInfo/interfaceInfo/g' -e 's/arm64ClassName/interfaceClassName/g' -e 's/arm64InterfaceName/interfaceName/g' -e 's/arm64GlobalKey/interfaceGlobalKey/g' -e 's/new compiler.SType(compiler.TK.Struct, 0, className)/interfaceType(TK.Struct, className)/g' -e 's/new syntax.Node(syntax.N.Name)/interfaceNode(N.Name, nil)/g' "$root/mehc/arm64_interface_value_code.meh" > "$tmp/unit/interface_value.meh"
cp "$root/tests/toolchain/fixtures/arm64_interface_value_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ClosureFieldsCode/arm64TestClosureFieldsCode/g' -e 's/StructInfo/CaptureInfo/g' -e 's/arm64ClassFieldOffset/captureOffset/g' -e 's/arm64StorageSize/captureStorageSize/g' -e 's/arm64StoreCallArgumentCode/captureArgument/g' -e 's/new syntax.Node(syntax.N.Name)/interfaceNode(N.Name, nil)/g' "$root/mehc/arm64_closure_code.meh" > "$tmp/unit/closure.meh"
sed -n '/^fn arm64CaptureMember(/,/^}/p' "$root/mehc/arm64_closures.meh" | sed -e 's/new syntax.Node(syntax.N.Name)/interfaceNode(N.Name, nil)/g' -e 's/new syntax.Node(syntax.N.Member)/interfaceNode(N.Member, nil)/g' >> "$tmp/unit/closure.meh"
cp "$root/tests/toolchain/fixtures/arm64_closure_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64TemporaryClassFieldCode/arm64TestTemporaryClassFieldCode/g' -e 's/arm64ClassInfo/fieldInfo/g' -e 's/arm64TsanReadFieldCode/fieldMockReadCode/g' -e 's/arm64TsanReadSavedFieldCode/fieldMockSavedCode/g' "$root/mehc/arm64_field_read_code.meh" > "$tmp/unit/field_read.meh"
cp "$root/tests/toolchain/fixtures/arm64_field_read_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_scalar_field_code.meh" > "$tmp/unit/scalar_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_scalar_field_code_unit.meh" "$tmp/unit/"
sed -n '/^fn arm64CompoundFieldValueCode(/,/^}/p' "$root/mehc/arm64_class_fields.meh" | sed -e 's/arm64ExpressionCode/compoundFieldExpression/g' -e 's/arm64StructFieldRoot/compoundFieldRoot/g' -e 's/new syntax.Node(syntax.N.Name)/interfaceNode(N.Name, nil)/g' -e 's/new syntax.Node(syntax.N.Member)/interfaceNode(N.Member, nil)/g' -e 's/new syntax.Node(syntax.N.Binary)/interfaceNode(N.Binary, nil)/g' >> "$tmp/unit/scalar_field.meh"
sed -n '/^fn arm64CopyLocalScope(/,/^}/p' "$root/mehc/arm64_backend_locals.meh" >> "$tmp/unit/scalar_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_compound_field_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64GlobalKey/interfaceGlobalKey/g' -e 's/arm64EntryCancellationTableCode/fieldCancelEntryCode/g' "$root/mehc/arm64_field_cancellation.meh" > "$tmp/unit/field_cancellation.meh"
sed -n '/^fn arm64EntryCancellationTableCode(/,/^}/p' "$root/mehc/arm64_cancellation_code.meh" | sed -e 's/arm64EntryCancellationTableCode/fieldCancelEntryCode/g' -e 's/arm64CancellationTableCode/fieldCancelTableCode/g' >> "$tmp/unit/field_cancellation.meh"
cp "$root/tests/toolchain/fixtures/arm64_field_cancellation_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CancellationSlotCallback/cancelTableCallback/g' "$root/mehc/arm64_cancellation_code.meh" > "$tmp/unit/cancellation_code.meh"
sed -n '/^fn arm64ForgetCancellationFrameCode(/,/^}/p' "$root/mehc/arm64_cancellation.meh" >> "$tmp/unit/cancellation_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_cancellation_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_coroutine_stack.meh" "$tmp/unit/coroutine_stack.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_cancellation_tuple_code.meh" > "$tmp/unit/cancellation_tuple_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_cancellation_tuple_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_embed_code.meh" "$root/tests/toolchain/fixtures/arm64_embed_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_reference_index.meh" > "$tmp/unit/reference_index.meh"
sed -n '/^fn arm64RuntimeSymbols(/,/^}/p' "$root/mehc/arm64_startup.meh" >> "$tmp/unit/reference_index.meh"
cp "$root/tests/toolchain/fixtures/arm64_reference_index_unit.meh" "$tmp/unit/"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/coroutine_tail.meh"
sed -n '/^fn arm64CoroutineTailWrapperCode(/,/^}/p' "$root/mehc/arm64_coroutine_wrapper_code.meh" >> "$tmp/unit/coroutine_tail.meh"
sed -n '/^fn arm64CoroutinePairCode(/,/^}/p' "$root/mehc/arm64_coroutine_wrapper_code.meh" >> "$tmp/unit/coroutine_tail.meh"
sed -n '/^fn arm64CoroutineWrapperFrameCode(/,/^}/p' "$root/mehc/arm64_coroutine_wrapper_code.meh" >> "$tmp/unit/coroutine_tail.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_entry_adapter_code.meh" > "$tmp/unit/entry_adapter.meh"
cp "$root/tests/toolchain/fixtures/arm64_coroutine_tail_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e '/^fn arm64InterfaceArgumentOwners(/,/^}/d' -e 's/compiler.FnSig/TestSignature/g' -e 's/arm64CancellationTableCode/argCancelTable/g' -e 's/new compiler.SType(compiler.TK.Interface, 0, "any")/lifetimeType(TK.Interface, "any")/g' "$root/mehc/arm64_argument_cancellation_code.meh" > "$tmp/unit/argument_cancellation.meh"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n' > "$tmp/unit/argument_cancellation_table.meh"
{
	sed -n '/^fn arm64CExtern(/,/^}/p' "$root/mehc/arm64_c_extern.meh"
	sed -n '/^fn arm64ConsumesStringParameter(/,/^}/p' "$root/mehc/arm64_string_lifetimes.meh"
	sed -n '/^fn arm64ConsumesCollectionParameter(/,/^}/p' "$root/mehc/arm64_collection_lifetimes.meh"
	sed -n '/^fn arm64ConsumesClassParameter(/,/^}/p' "$root/mehc/arm64_class_lifetimes.meh"
} | sed 's/compiler.FnSig/TestSignature/g' >> "$tmp/unit/argument_cancellation.meh"
sed -n '/^fn arm64CancellationTableCode(/,/^}/p' "$root/mehc/arm64_cancellation_code.meh" | sed -e 's/arm64CancellationTableCode/argCancelRealTable/g' -e 's/arm64CancellationSlotCallback/argCancelCallback/g' -e 's/_mehfn.coroFrameRelease/_arg_temp_frame_release/g' -e 's/_mehfn.coroFrameRegister/_arg_temp_frame_register/g' >> "$tmp/unit/argument_cancellation_table.meh"
cp "$root/tests/toolchain/fixtures/arm64_argument_cancellation_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_external_argument_code.meh" > "$tmp/unit/external_argument_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_external_argument_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_c_record_field_code.meh" > "$tmp/unit/c_record_field_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_c_record_field_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CRecordSupported/argumentRecordSupported/g' -e 's/arm64CRecordLarge/argumentRecordLarge/g' -e 's/arm64CRecordWords/argumentRecordWords/g' -e 's/arm64CRecordLayout/argumentRecordLayout/g' -e 's/arm64CRecordPackFieldsCode/argumentRecordPack/g' -e 's/_mehfn.runtimeRawAlloc/_record_arg_alloc/g' "$root/mehc/arm64_c_record_argument_code.meh" > "$tmp/unit/c_record_argument_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_c_record_argument_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64StructName/zeroName/g' -e 's/arm64ClassInfo/zeroInfo/g' -e 's/arm64OwningFields/zeroFields/g' -e 's/arm64PlainStructType/zeroPlain/g' -e 's/arm64StructZeroSymbol/zeroSymbol/g' "$root/mehc/arm64_struct_zero_code.meh" > "$tmp/unit/struct_zero_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_struct_zero_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CRecordSupported/argumentRecordSupported/g' -e 's/arm64CRecordLarge/argumentRecordLarge/g' -e 's/arm64CRecordWords/argumentRecordWords/g' -e 's/arm64CRecordHFA/resultHFA/g' -e 's/arm64CRecordResultOffset/resultOffset/g' -e 's/arm64ZeroStructCode/resultZero/g' -e 's/arm64CRecordUnpackFieldsCode/resultUnpack/g' -e 's/_mehfn.runtimeRawFree/_result_free/g' "$root/mehc/arm64_c_record_result_code.meh" > "$tmp/unit/c_record_result_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_c_record_result_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64OwnCollectionCode/listIndexMockOwnCode/g' -e 's/arm64FieldRootCancellationType/listIndexMockCancellationType/g' -e 's/arm64RegisterFieldRootCancellationCode/listIndexMockRegisterCode/g' "$root/mehc/arm64_list_index_code.meh" > "$tmp/unit/list_index_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_list_index_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64ListIndexRootedAddressCode/listReadMockIndexCode/g' -e 's/arm64CopyStructCode/listReadMockCopyCode/g' -e 's/arm64RetainPairTupleCode/listReadMockPairCode/g' -e 's/arm64RetainStringCode/listReadMockStringCode/g' -e 's/arm64RetainCollectionCode/listReadMockCollectionCode/g' -e 's/arm64RetainClassCode/listReadMockClassCode/g' -e 's/arm64RetainInterfaceCode/listReadMockInterfaceCode/g' -e 's/arm64ReleaseCollectionCode/listReadMockDropCode/g' "$root/mehc/arm64_list_read_code.meh" > "$tmp/unit/list_read_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_list_read_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64OwnPairTupleCode/listWordOwnCode/g' -e 's/_mehfn.runtimeRawAlloc/_list_word_alloc/g' "$root/mehc/arm64_list_value_code.meh" > "$tmp/unit/list_value_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_list_value_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CollectionCallback/storeBoxCallback/g' -e 's/arm64ListStoreIndexCode/storeIndexCode/g' -e 's/arm64ListElementWordCode/storeValueCode/g' -e 's/arm64OwnStringCode/storeOwnStringCode/g' -e 's/arm64OwnCollectionCode/storeOwnCollectionCode/g' -e 's/arm64OwnClassCode/storeOwnClassCode/g' -e 's/arm64OwnStructCode/storeOwnStructCode/g' -e 's/arm64ReleaseCollectionCode/storeDropCollectionCode/g' -e 's/arm64ReleaseClassCode/storeDropClassCode/g' -e 's/arm64ReleaseStructCode/storeDropStructCode/g' -e 's/ret arm64ReleaseTupleListBoxCode(/ret storeDropBoxCode(/g' -e 's/arm64ReleasePairTupleCode/storeBoxPairCode/g' -e 's/arm64CleanupListReceiverCode/storeRootCode/g' -e 's/arm64BinaryCode/storeBinaryCode/g' -e 's/_mehfn.strRelease/_store_drop1/g' -e 's/_mehfn.runtimeRawFree/_store_box_free/g' "$root/mehc/arm64_list_store_code.meh" > "$tmp/unit/list_store_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_list_store_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CollectionCallback/ilistBoxCallback/g' -e 's/arm64InterfaceValueCode/ilistValueCode/g' -e 's/arm64OwnInterfaceCode/ilistOwnCode/g' -e 's/arm64ReleaseInterfaceMatchCode/ilistReleaseCode/g' -e 's/arm64ListStoreIndexCode/ilistIndexCode/g' -e 's/arm64CleanupListReceiverCode/ilistRootCode/g' -e 's/arm64ClassName/ilistClassName/g' -e 's/arm64ClassReleasable/ilistClassReleasable/g' -e 's/arm64FunctionReferenceClass/ilistFunctionClass/g' -e 's/arm64UseClassDealloc/ilistUseDealloc/g' -e 's/new compiler.SType(compiler.TK.Struct, 0, className)/interfaceType(TK.Struct, className)/g' -e 's/_mehfn.runtimeRawAlloc/_ilist_alloc/g' -e 's/_mehfn.runtimeRawFree/_ilist_free/g' "$root/mehc/arm64_interface_list_code.meh" > "$tmp/unit/interface_list_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_interface_list_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/syntax.N.New/syntax.N.Other/g' -e 's/arm64ClassReleasable/poolValueClassReleasable/g' -e 's/arm64UseClassDealloc/poolValueUseClass/g' -e 's/arm64ClassName/poolValueClassName/g' -e 's/arm64ClassDeallocSymbol/poolValueClassSymbol/g' -e 's/arm64CollectionCallback/poolValueCollectionCallback/g' -e 's/_mehfn.poolTrack/_pool_register/g' "$root/mehc/arm64_pool_value_code.meh" > "$tmp/unit/pool_value_code.meh"
sed -n '/^fn arm64PoolSlot(/,/^}/p' "$root/mehc/arm64_pools.meh" >> "$tmp/unit/pool_value_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_pool_value_code_unit.meh" "$tmp/unit/"
sed -i '' 's/arm64TrackPoolValueCode/arm64TestTrackPoolValueCode/g' "$tmp/unit/arm64_expression_code.meh" "$tmp/unit/interface_value.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64ListTypeFor/ctorListTypeFor/g' -e 's/arm64Assignable/ctorTypesAssignable/g' -e 's/arm64ListElementAssignable/ctorElementAssignable/g' -e 's/arm64ListElementWordCode/ctorWordCode/g' -e 's/arm64InterfaceListWordCode/ctorInterfaceCode/g' -e 's/arm64OwnStringCode/ctorOwnStringCode/g' -e 's/arm64OwnCollectionCode/ctorOwnCollectionCode/g' -e 's/arm64OwnClassCode/ctorOwnClassCode/g' -e 's/arm64OwnStructCode/ctorOwnStructCode/g' -e 's/arm64TrackPoolValueCode/ctorPoolCode/g' -e 's/_mehfn.bytesNew/_ctor_bytes/g' -e 's/_mehfn.bytesAppend/_ctor_append/g' -e 's/_mehfn.runtimeRawAlloc/_ctor_alloc/g' -e 's/_mehfn.listNew/_ctor_list/g' "$root/mehc/arm64_list_literal_code.meh" > "$tmp/unit/list_literal_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_list_literal_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/_mehfn.bytesAppend/_append_bytes/g' -e 's/_mehfn.listGrow/_append_grow/g' "$root/mehc/arm64_list_append_code.meh" > "$tmp/unit/list_append_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_list_append_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_slice_bounds_code.meh" > "$tmp/unit/slice_bounds_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_slice_bounds_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64CopyStructCode/sliceCopyRecordCode/g' -e 's/arm64RetainInterfaceCode/sliceCopyRetainInterfaceCode/g' -e 's/arm64BoxInterfaceCode/sliceCopyBoxInterfaceCode/g' -e 's/_mehfn.runtimeRawAlloc/_slice_alloc/g' -e 's/_mehfn.listNew/_slice_list/g' -e 's/_mehfn.strRetain/_slice_retain1/g' -e 's/_mehfn.listRetain/_slice_retain2/g' -e 's/_mehfn.mapRetain/_slice_retain3/g' -e 's/_mehfn.retain/_slice_retain4/g' "$root/mehc/arm64_slice_copy_code.meh" > "$tmp/unit/slice_copy_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_slice_copy_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_call_load_code.meh" > "$tmp/unit/call_load_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_call_load_code_unit.meh" "$tmp/unit/"
cp "$root/mehc/arm64_stack_stores.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_result_register_code.meh" > "$tmp/unit/result_register_code.meh"
sed -n '/^fn arm64ResultSlotOffset(/,/^}/p; /^fn arm64ResultWordOperand(/,/^}/p' "$root/mehc/arm64_call_results.meh" >> "$tmp/unit/result_register_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_result_register_code_unit.meh" "$tmp/unit/"
sed -e '/^@inc compiler$/d' -e 's/arm64OwnPairTupleCode/returnOwnPair/g' -e 's/arm64OwnInterfaceCode/returnOwnInterface/g' -e 's/arm64OwnCollectionCode/returnOwnCollection/g' -e 's/arm64OwnClassCode/returnOwnClass/g' -e 's/arm64OwnStructCode/returnOwnStruct/g' -e 's/arm64OwnStringCode/returnOwnString/g' "$root/mehc/arm64_return_value_code.meh" | sed '/^fn arm64EmitIndirectReturn(/,$d' > "$tmp/unit/return_value_code.meh"
sed -n '/^fn arm64ResultFieldSize(/,/^}/p; /^fn arm64ResultFieldOffset(/,/^}/p' "$root/mehc/arm64_backend_layout.meh" | sed 's/arm64TupleWords/cleanupWords/g' >> "$tmp/unit/return_value_code.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_string_compound_code.meh" > "$tmp/unit/string_compound_code.meh"
cp "$root/tests/toolchain/fixtures/arm64_return_value_code_unit.meh" "$tmp/unit/"
sed -n '/^fn arm64ListAppendIndexedAddressCode(/,/^}/p; /^fn arm64ListAppendIndexedAccessCode(/,/^}/p' "$root/mehc/arm64_list_append_value_code.meh" >> "$tmp/unit/list_append_code.meh"
sed -e '/^@inc compiler$/d' -e 's/arm64GlobalKey/interfaceGlobalKey/g' -e 's/arm64ClassInfo/fieldRootInfo/g' -e 's/arm64ClassFieldOffset/fieldRootOffset/g' -e 's/arm64ClassField(/fieldRootField(/g' -e 's/arm64OwnClassCode/fieldRootOwn/g' -e 's/arm64ReleaseClassCode/fieldRootDropClass/g' -e 's/arm64ReleaseCollectionCode/fieldRootDropList/g' -e 's/arm64RegisterFieldRootCancellation/fieldRootCancel/g' -e 's/arm64ListIndexAddressCode/fieldRootIndexCode/g' "$root/mehc/arm64_field_root_code.meh" > "$tmp/unit/field_root.meh"
sed -n '/^fn arm64GlobalAddressInstructions(/,/^}/p' "$root/mehc/arm64_shared_imports.meh" >> "$tmp/unit/field_root.meh"
cp "$root/tests/toolchain/fixtures/arm64_field_root_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_tsan_field_code.meh" > "$tmp/unit/tsan_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_tsan_field_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_tsan_access_code.meh" > "$tmp/unit/tsan_access.meh"
cp "$root/tests/toolchain/fixtures/arm64_tsan_access_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_teardown_field_code.meh" > "$tmp/unit/teardown_field.meh"
sed '/^@inc compiler$/d' "$root/mehc/arm64_tuple_field_code.meh" > "$tmp/unit/tuple_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_tuple_field_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_reference_field_code.meh" > "$tmp/unit/reference_field.meh"
sed -n '/^fn arm64ManualDeferCellField(/,/^}/p' "$root/mehc/arm64_interface_lifetimes.meh" >> "$tmp/unit/reference_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_reference_field_code_unit.meh" "$tmp/unit/"
sed '/^@inc compiler$/d' "$root/mehc/arm64_weak_field_code.meh" > "$tmp/unit/weak_field.meh"
cp "$root/tests/toolchain/fixtures/arm64_weak_field_code_unit.meh" "$tmp/unit/"
sed -n '/^fn arm64FunctionReferenceClass(/,/^}/p' "$root/mehc/arm64_backend_calls.meh" >> "$tmp/unit/interface_value.meh"
printf '@mod mehc\n@inc arm64\n@inc arm64obj\n@inc strings\n' > "$tmp/unit/output.meh"
sed -n '/^fn arm64PlainCodeLabel/,$p' "$root/mehc/arm64_output_code.meh" >> "$tmp/unit/output.meh"
sed -n '/^fn arm64AppendCode(/,/^}/p' "$root/mehc/arm64_output_code.meh" >> "$tmp/unit/output.meh"
sed -n '/^fn arm64EmitWideTupleAssignment(/,/^}/p' "$root/mehc/arm64_wide_tuples.meh" >> "$tmp/unit/output.meh"
sed -n '/^fn arm64Label(/,/^}/p' "$root/mehc/arm64_backend_object.meh" >> "$tmp/unit/output.meh"
sed -n '/^fn arm64StringData(/,/^}/p; /^fn arm64NewStringData(/,/^}/p' "$root/mehc/arm64_backend_object.meh" >> "$tmp/unit/output.meh"
sed -n '/^fn DecodeString(/,/^}/p' "$root/stdlib/syntax/dump.meh" >> "$tmp/unit/output.meh"
sed -n '/^fn arm64SupportedOperator(/,/^}/p; /^fn arm64BinaryOperandType(/,/^}/p' "$root/mehc/arm64_backend_types.meh" >> "$tmp/unit/output.meh"
sed -i '' '/^@inc compiler$/d' "$tmp/unit/arm64_expression_code.meh" "$tmp/unit/arm64_local_value_code.meh" "$tmp/unit/arm64_normalise_code.meh"
sed -i '' '/^@inc compiler$/d' "$tmp/unit/arm64_cast_code.meh"
printf '@mod mehc\n@inc arm64\n' > "$tmp/unit/locals.meh"
sed -n '/^fn arm64Slot(/,/^}/p' "$root/mehc/arm64_backend_locals.meh" >> "$tmp/unit/locals.meh"
sed -n '/^fn arm64ConvertResultCode(/,/^}/p' "$root/mehc/arm64_call_results.meh" >> "$tmp/unit/locals.meh"
cp -R "$root/tests/object/reloccheck" "$tmp/unit/"
export MEH_CACHE_DIR="$tmp/cache"
timeout_bin=$(command -v gtimeout || command -v timeout)
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
# Standalone C entry points must not become native siblings of Meh fixtures.
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_normalise_check.c" -o "$tmp/check.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_arithmetic_check.c" -o "$tmp/arithmetic.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_variant_binding_check.c" -o "$tmp/variant-binding.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_cast_check.c" -o "$tmp/casts.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_unary_check.c" -o "$tmp/unary.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_boolean_check.c" -o "$tmp/boolean.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_condition_check.c" -o "$tmp/condition.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_control_check.c" -o "$tmp/control.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_raw_access_check.c" -o "$tmp/raw.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_literal_check.c" -o "$tmp/literal.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -ffp-contract=off -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_float_check.c" -o "$tmp/float.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_local_initial_check.c" -o "$tmp/initial.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_local_owner_check.c" -o "$tmp/owner.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_pair_owner_check.c" -o "$tmp/pair-owner.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_reference_lifetime_check.c" -o "$tmp/reference-lifetime.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_slot_cleanup_check.c" -o "$tmp/slot-cleanup.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_scope_cleanup_check.c" -o "$tmp/scope-cleanup.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_ownership_check.c" -o "$tmp/ownership.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_wide_tuple_check.c" -o "$tmp/wide-tuple.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_call_argument_check.c" -o "$tmp/call-argument.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_call_argument_ownership_check.c" -o "$tmp/call-argument-ownership.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_interface_value_check.c" -o "$tmp/interface-value.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_closure_check.c" -o "$tmp/closure.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_field_read_check.c" -o "$tmp/field.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_scalar_field_check.c" -o "$tmp/scalar-field.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_field_root_check.c" -o "$tmp/field-root.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_cancellation_check.c" -o "$tmp/cancellation.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_argument_cancellation_check.c" -o "$tmp/argument-cancellation.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_external_argument_check.c" -o "$tmp/external-argument.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_c_record_field_check.c" -o "$tmp/record-field.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_c_record_argument_check.c" -o "$tmp/record-argument.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_struct_zero_check.c" -o "$tmp/struct-zero.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_c_record_result_check.c" -o "$tmp/record-result.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_list_index_check.c" -o "$tmp/list-index.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_list_read_check.c" -o "$tmp/list-read.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_list_value_check.c" -o "$tmp/list-value.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_list_store_check.c" -o "$tmp/list-store.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_interface_list_check.c" -o "$tmp/interface-list.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_pool_value_check.c" -o "$tmp/pool-value.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_list_literal_check.c" -o "$tmp/list-literal.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_list_append_check.c" -o "$tmp/list-append.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_slice_bounds_check.c" -o "$tmp/slice-bounds.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_slice_copy_check.c" -o "$tmp/slice-copy.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_call_load_check.c" -o "$tmp/call-load.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_result_register_check.c" -o "$tmp/result-register.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_tuple_field_check.c" -o "$tmp/tuple-field.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_reference_field_check.c" -o "$tmp/reference-field.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_weak_field_check.c" -o "$tmp/weak-field.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_equality_check.c" -o "$tmp/equality.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_dealloc_check.c" -o "$tmp/dealloc.o"
run /usr/bin/clang -std=c11 -Wall -Wextra -Werror -c "$root/tests/toolchain/fixtures/arm64_reference/arm64_record_helper_check.c" -o "$tmp/record-helper.o"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
run env MEH_TRACE_PHASES=1 "$timeout_bin" -k 5 "${MEH_ARM64_CODE_BUILD_TIMEOUT:-180}" "$compiler" build "$tmp/unit" --target darwin/arm64 --stdlib "$stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
if ! grep -Eq '^MEH_METRIC 1 modules .* arm64-object-native$' "$tmp/command.log"; then
	printf 'ARM64 code harness did not use the native producer\n' >&2
	exit 1
fi
# The full machine corpus is substantially larger than individual controls.
MEH_ARM64_CODE_OUTPUT="$tmp/generated" "$timeout_bin" -k 5 60 "$tmp/test"
for source in generated generated.reference; do
	run /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$source.s" -o "$tmp/apple.o"
	run "$mc" -triple=aarch64-apple-macos11 -mattr=+crc -filetype=obj "$tmp/$source.s" -o "$tmp/llvm.o"
	for control in apple llvm; do
		MEH_ARM64_CODE_OUTPUT="$tmp/generated" MEH_ARM64_CODE_CONTROL="$tmp/$control.o" "$timeout_bin" -k 5 30 "$tmp/test"
	done
	for object in generated apple llvm; do
		run /usr/bin/clang "$tmp/$object.o" "$tmp/check.o" "$tmp/arithmetic.o" "$tmp/variant-binding.o" "$tmp/casts.o" "$tmp/unary.o" "$tmp/boolean.o" "$tmp/condition.o" "$tmp/control.o" "$tmp/raw.o" "$tmp/literal.o" "$tmp/float.o" "$tmp/initial.o" "$tmp/owner.o" "$tmp/pair-owner.o" "$tmp/reference-lifetime.o" "$tmp/slot-cleanup.o" "$tmp/scope-cleanup.o" "$tmp/ownership.o" "$tmp/wide-tuple.o" "$tmp/call-argument.o" "$tmp/call-argument-ownership.o" "$tmp/interface-value.o" "$tmp/closure.o" "$tmp/field.o" "$tmp/scalar-field.o" "$tmp/field-root.o" "$tmp/cancellation.o" "$tmp/argument-cancellation.o" "$tmp/external-argument.o" "$tmp/record-field.o" "$tmp/record-argument.o" "$tmp/struct-zero.o" "$tmp/record-result.o" "$tmp/list-index.o" "$tmp/list-read.o" "$tmp/list-value.o" "$tmp/list-store.o" "$tmp/interface-list.o" "$tmp/pool-value.o" "$tmp/list-literal.o" "$tmp/list-append.o" "$tmp/slice-bounds.o" "$tmp/slice-copy.o" "$tmp/call-load.o" "$tmp/result-register.o" "$tmp/tuple-field.o" "$tmp/reference-field.o" "$tmp/weak-field.o" "$tmp/equality.o" "$tmp/dealloc.o" "$tmp/record-helper.o" -o "$tmp/check"
		"$timeout_bin" -k 5 15 "$tmp/check"
	done
done
run "$timeout_bin" -k 5 90 "$compiler" build "$root/tests/toolchain/fixtures/arm64_value_identities.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/identities" --force
if ! env MEH_LEAK=1 "$timeout_bin" -k 5 15 "$tmp/identities" > "$tmp/identities.stdout" 2> "$tmp/identities.stderr"; then
	cat "$tmp/identities.stdout" "$tmp/identities.stderr" >&2; exit 1
fi
printf 'value identities ok\n' > "$tmp/identities.expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/identities.expected.stderr"
cmp "$tmp/identities.expected.stdout" "$tmp/identities.stdout"
cmp "$tmp/identities.expected.stderr" "$tmp/identities.stderr"
for invalid in condition name got jump_name jump_got jump_immediate jump_operand label_name; do
	if MEH_ARM64_LOCAL_BRANCH_INVALID="$invalid" "$timeout_bin" -k 5 30 "$tmp/test" > "$tmp/invalid.log" 2>&1; then exit 1; else result=$?; fi
	test "$result" = 1
	grep -q '^error: ' "$tmp/invalid.log"
done
printf 'ARM64 code: scalar FP, literals/data, raw memory, condition/Boolean/unary/cast edges, local reads, expression hooks and assembler controls passed\n'
