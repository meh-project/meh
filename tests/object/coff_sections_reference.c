#pragma section(".payload", read)
__declspec(allocate(".payload")) const unsigned char payload[3] = {17, 23, 31};
#pragma section(".long_payload", read)
__declspec(allocate(".long_payload")) const unsigned char long_payload[2] = {41, 43};
unsigned char zeroes[32];
__declspec(dllexport) int SectionsProbe(void) { return payload[0]; }
