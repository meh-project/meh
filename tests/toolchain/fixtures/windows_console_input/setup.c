typedef unsigned short uint16;
typedef unsigned int uint32;
typedef unsigned long long handle;

struct input_record {
	uint16 type;
	uint16 padding;
	uint32 down;
	uint16 repeat;
	uint16 key;
	uint16 scan;
	uint16 character;
	uint32 control;
};

extern int FreeConsole(void);
extern int AllocConsole(void);
extern handle CreateFileW(const uint16 *, uint32, uint32, handle, uint32, uint32, handle);
extern handle GetStdHandle(uint32);
extern int SetStdHandle(uint32, handle);
extern int SetConsoleMode(handle, uint32);
extern int WriteConsoleInputW(handle, const struct input_record *, uint32, uint32 *);

static const uint16 console_input[] = {'C', 'O', 'N', 'I', 'N', '$', 0};
static struct input_record key = {.type = 1, .down = 1, .repeat = 1};

long long console_fixture(uint32 unit)
{
	const uint32 stdin_handle = 0xfffffff6;
	if (unit == 0) {
		FreeConsole();
		if (!AllocConsole()) return 20;
		handle input = CreateFileW(console_input, 0xc0000000, 3, 0, 3, 0, 0);
		if (input == (handle)-1 || !SetStdHandle(stdin_handle, input)) return 21;
		if (!SetConsoleMode(input, 0)) return 22;
		return 0;
	}
	key.character = (uint16)unit;
	uint32 written;
	if (!WriteConsoleInputW(GetStdHandle(stdin_handle), &key, 1, &written) || written != 1) return 23;
	return 0;
}
