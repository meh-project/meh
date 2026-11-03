// Compare the native model with Go's independent Mach-O container reader.
package main

import (
	"debug/macho"
	"fmt"
	"os"
)

func main() {
	f, err := macho.Open(os.Args[1])
	if err != nil {
		panic(err)
	}
	defer f.Close()
	fmt.Printf("H %d %d %d %d\n", f.Cpu, f.SubCpu, f.Type, f.Flags)
	for _, s := range f.Sections {
		zero := s.Flags&255 == 1 || s.Flags&255 == 12 || s.Flags&255 == 18
		backed := !zero
		if uint32(f.Type) == 10 && s.Offset == 0 {
			backed = false
		}
		fmt.Printf("S %s %s %d %d %d %d %d %t %t\n", s.Seg, s.Name, s.Addr, s.Size, s.Offset, s.Align, s.Flags, zero, backed)
	}
}
