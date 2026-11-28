__declspec(dllimport) int DefOrdinal(void);
__declspec(dllimport) int Shared;
__declspec(dllimport) unsigned Forward(void);
__declspec(dllimport) int Name_x00(void);

int verify_definition(void)
{
	if (Shared != 17) return 1;
	if (!Forward()) return 2;
	if (Name_x00() != 73) return 3;
	return DefOrdinal();
}
