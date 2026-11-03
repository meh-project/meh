#include <stdint.h>
#include "meh_bridge.h"

int64_t InspectPoint(Point p) {
	return p.x * 1000 + p.y;
}

Point MakePoint(void) {
	Point p;
	p.x = 40;
	p.y = 2;
	return p;
}

void PointPair(meh_ret_PointPair *out) {
	out->f0.x = 5;
	out->f0.y = 6;
	out->f1 = 7;
}

Person MakePerson(void) {
	Person p;
	p.name = meh_str_new("bob", 3);
	p.age = 44;
	return p;
}

meh_interface RoundTrip(meh_interface g) {
	return g;
}
