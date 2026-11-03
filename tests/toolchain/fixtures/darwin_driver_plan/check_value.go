// This independent Mach-O reader checks the linked fixture's actual instruction.
package main

import (
	"debug/macho"
	"encoding/binary"
	"fmt"
	"os"
	"strconv"
)

func main() {
	if len(os.Args) != 3 {
		panic("usage: check-value IMAGE VALUE")
	}
	value, err := strconv.ParseUint(os.Args[2], 10, 16)
	if err != nil {
		panic(err)
	}
	image, err := macho.Open(os.Args[1])
	if err != nil {
		panic(err)
	}
	defer image.Close()
	if image.Symtab == nil {
		panic("missing symbol table")
	}
	for _, symbol := range image.Symtab.Syms {
		if symbol.Name != "_fixtureValue" || symbol.Sect == 0 || int(symbol.Sect) > len(image.Sections) {
			continue
		}
		section := image.Sections[symbol.Sect-1]
		data, err := section.Data()
		if err != nil {
			panic(err)
		}
		offset := symbol.Value - section.Addr
		if offset > uint64(len(data)) || uint64(len(data))-offset < 8 {
			panic("fixture symbol outside section")
		}
		if binary.LittleEndian.Uint32(data[offset:]) != 0xd2800000|uint32(value)<<5 || binary.LittleEndian.Uint32(data[offset+4:]) != 0xd65f03c0 {
			panic("linked fixture retains the wrong provider generation")
		}
		fmt.Printf("linked fixture value: %d\n", value)
		return
	}
	panic("missing fixture symbol")
}
