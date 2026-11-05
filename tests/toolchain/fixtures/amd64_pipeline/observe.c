#include <stdint.h>
uint64_t pipeline_order;
uint64_t pipeline_observe(uint64_t value)
{
	pipeline_order = pipeline_order * 10 + value;
	return value;
}
