__declspec(dllimport) int DefOrdinal(void);
__declspec(dllimport) int Shared;
__declspec(dllimport) unsigned Forward(void);

int verify_definition(void)
{
	if (Shared != 17) return 1;
	if (!Forward()) return 2;
	return DefOrdinal();
}
