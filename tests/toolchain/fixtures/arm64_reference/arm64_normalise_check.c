#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

#define DECLARE(name) \
	extern uint64_t norm_##name(uint64_t); \
	extern double convert_##name##_f32(uint64_t); \
	extern double convert_##name##_f64(uint64_t)
DECLARE(i8);
DECLARE(i16);
DECLARE(i32);
DECLARE(i64);
DECLARE(u8);
DECLARE(u16);
DECLARE(u32);
DECLARE(u64);
extern uint64_t norm_bool(uint64_t);
extern uint64_t norm_raw_bool(uint64_t);
extern uint64_t norm_chain_0(void);
extern uint64_t norm_chain_1(void);
#define CSET_CASES(X) X(0) X(1) X(2) X(3) X(4) X(5) X(6) X(7) X(8) X(9) X(10) X(11) X(12) X(13)
#define CSET_DECLARE(n) extern uint64_t norm_cset_##n(uint64_t);
CSET_CASES(CSET_DECLARE)

/* The relocation fixture's unused call still needs its external definition. */
void external(void) {}
int check_casts(void);
int check_unary(void);
int check_boolean(void);
int check_conditions(void);
int check_control(void);
int check_raw_access(void);
int check_literals(void);
int check_floats(void);
int check_local_initial(void);
int check_local_owners(void);
int check_pair_owners(void);
int check_reference_lifetimes(void);
int check_slot_cleanup(void);
int check_scope_cleanup(void);
int check_ownership(void);
int check_wide_tuples(void);
int check_call_arguments(void);
int check_call_argument_ownership(void);
int check_interface_values(void);
int check_closure_captures(void);
int check_field_reads(void);
int check_scalar_fields(void);
int check_field_roots(void);
int check_cancellation_tables(void);
int check_argument_cancellation(void);
int check_external_arguments(void);
int check_record_fields(void);
int check_record_arguments(void);
int check_struct_zeros(void);
int check_record_results(void);
int check_list_indices(void);
int check_list_reads(void);
int check_list_words(void);
int check_list_stores(void);
int check_interface_lists(void);
int check_pool_values(void);
int check_list_literals(void);
int check_list_append_storage(void);
int check_slice_bounds(void);
int check_slice_copies(void);
int check_call_loads(void);
int check_result_registers(void);
int check_tuple_fields(void);
int check_reference_fields(void);
int check_weak_fields(void);
int check_equality_helpers(void);
int check_dealloc_helpers(void);
int check_record_helpers(void);

static uint64_t reference(uint64_t value, unsigned width, bool is_signed)
{
	if (width == 64)
		return value;
	uint64_t mask = (UINT64_C(1) << width) - 1;
	uint64_t result = value & mask;
	if (is_signed && (result & (UINT64_C(1) << (width - 1))))
		result |= ~mask;
	return result;
}

int check_arithmetic(void);
int check_variant_bindings(void);

int main(void)
{
	if (norm_chain_0() != 0 || norm_chain_1() != 2) {
		fprintf(stderr, "Boolean chain value/flags changed\n");
		return 1;
	}
	if (check_equality_helpers()) return 1;
	if (check_dealloc_helpers()) return 1;
	if (check_record_helpers()) return 1;
	if (check_arithmetic()) return 1;
	if (check_variant_bindings()) return 1;
	static const struct {
		const char *name;
		unsigned width;
		bool is_signed;
		uint64_t (*normalise)(uint64_t);
		double (*float32)(uint64_t);
		double (*float64)(uint64_t);
	} cases[] = {
#define ROW(name, width, sign) {#name, width, sign, norm_##name, convert_##name##_f32, convert_##name##_f64}
		ROW(i8, 8, true), ROW(i16, 16, true), ROW(i32, 32, true), ROW(i64, 64, true),
		ROW(u8, 8, false), ROW(u16, 16, false), ROW(u32, 32, false), ROW(u64, 64, false)
	};
	static const uint64_t inputs[] = {
		0, 1, 2, 3, 127, 128, 255, 256, 32767, 32768, 65535, 65536,
		UINT64_C(16777217), UINT64_C(2147483647), UINT64_C(2147483648),
		UINT64_C(4294967295), UINT64_C(4294967296), UINT64_C(4294967297),
		UINT64_C(0x123456789abcdef0), UINT64_C(0x7fffffffffffffff),
		UINT64_C(0x8000000000000000), UINT64_MAX
	};
	for (size_t j = 0; j < sizeof inputs / sizeof inputs[0]; ++j) {
		uint64_t value = inputs[j];
		bool negative = (value >> 63) != 0;
		const bool expected_cset[] = {
			value != 0, value == 0, false, true, !negative, negative, true, false,
			value == 0, value != 0, negative, !negative, negative || value == 0, !negative && value != 0
		};
#define CSET_FUNCTION(n) norm_cset_##n,
		uint64_t (*const csets[])(uint64_t) = { CSET_CASES(CSET_FUNCTION) };
		for (size_t c = 0; c < sizeof csets / sizeof csets[0]; ++c) {
			if (csets[c](value) != 2 * (uint64_t)expected_cset[c]) {
				fprintf(stderr, "Boolean producer/flags failed for condition %zu\n", c);
				return 1;
			}
		}
		if (norm_bool(value) != (value != 0) || norm_raw_bool(value) != (value & 1)) {
			fprintf(stderr, "Boolean normalisation failed for %#" PRIx64 "\n", value);
			return 1;
		}
		for (size_t i = 0; i < sizeof cases / sizeof cases[0]; ++i) {
			uint64_t expected = reference(value, cases[i].width, cases[i].is_signed);
			double floating = (double)expected;
			if (cases[i].is_signed && (expected & (UINT64_C(1) << 63)))
				floating = -(double)((~expected) + 1);
			if (cases[i].normalise(value) != expected || cases[i].float32(value) != floating ||
				cases[i].float64(value) != floating) {
				fprintf(stderr, "%s normalisation/conversion failed for %#" PRIx64 "\n", cases[i].name, value);
				return 1;
			}
		}
	}
	if (check_casts()) return 1;
	if (check_unary()) return 1;
	if (check_boolean()) return 1;
	if (check_conditions()) return 1;
	if (check_control()) return 1;
	if (check_raw_access()) return 1;
	if (check_literals()) return 1;
	if (check_floats()) return 1;
	if (check_local_initial()) return 1;
	if (check_local_owners()) return 1;
	if (check_pair_owners()) return 1;
	return check_reference_lifetimes() || check_slot_cleanup() || check_scope_cleanup() || check_ownership() || check_wide_tuples() || check_call_arguments() || check_call_argument_ownership() || check_interface_values() || check_closure_captures() || check_field_reads() || check_scalar_fields() || check_field_roots() || check_cancellation_tables() || check_argument_cancellation() || check_external_arguments() || check_record_fields() || check_record_arguments() || check_struct_zeros() || check_record_results() || check_list_indices() || check_list_reads() || check_list_words() || check_list_stores() || check_interface_lists() || check_pool_values() || check_list_literals() || check_list_append_storage() || check_slice_bounds() || check_slice_copies() || check_call_loads() || check_result_registers() || check_tuple_fields() || check_reference_fields() || check_weak_fields();
}
