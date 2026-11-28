int _fltused;

typedef struct { double value; } Real;
typedef struct { unsigned long long left, right; } Words;
typedef struct { _Bool a, b, c; } Odd;
typedef struct { long long count; double scale; } Mixed;
typedef struct { Mixed head; long long tail; } Large;

Real record_real(Real value)
{
	value.value += 2.0;
	return value;
}

Words record_words(Words value)
{
	Words result = { value.right, value.left + 1 };
	return result;
}

Odd record_odd(Odd value)
{
	Odd result = { value.c, value.a, value.b };
	return result;
}

Mixed record_mixed(Mixed value, double scale, long long add)
{
	Mixed result = { value.count + add, value.scale * scale };
	return result;
}

Large record_large(long long a, double b, long long c, long long d,
	long long e, long long f, Large value, long long last)
{
	value.head.count += a + c + d + e + f + last;
	value.head.scale += b;
	value.tail += 11;
	return value;
}
