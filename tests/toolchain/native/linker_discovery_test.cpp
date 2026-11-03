#include "toolchain.h"

#include <iostream>

int main(int argc, char **argv) {
	if (argc != 5) return 2;
	const std::string name = argv[1];
	const auto tool = meh::requireLlvmTool(name == "linker" ? meh::llvmLinkerName(argv[3]) : name, argv[2], argv[3]);
	if (tool != argv[4]) {
		std::cerr << "expected " << argv[4] << ", got " << tool << '\n';
		return 1;
	}
	return 0;
}
