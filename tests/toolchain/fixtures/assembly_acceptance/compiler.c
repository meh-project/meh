#if defined(__x86_64__)
long double assembly_corpus_float(long double x, long double y)
{
	return x * y + 1.0L;
}
#else
double assembly_corpus_float(double x, double y)
{
	return x * y + 1.0;
}
#endif

int assembly_corpus_external(void);

int assembly_corpus_tail(void)
{
	return assembly_corpus_external() + 1;
}
