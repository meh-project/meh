package main

import (
	"debug/macho"
	"encoding/binary"
	"fmt"
	"math"
	"os"
)

type location struct {
	section *macho.Section
	offset  uint64
}

func fail(message string) {
	fmt.Fprintln(os.Stderr, "global data: "+message)
	os.Exit(1)
}

func (p location) data(width uint64) []byte {
	data, err := p.section.Data()
	if err != nil || p.offset > uint64(len(data)) || width > uint64(len(data))-p.offset {
		fail("data outside section")
	}
	return data[p.offset : p.offset+width]
}

func (p location) at(offset uint64) location {
	return location{p.section, p.offset + offset}
}

func (p location) pointer(f *macho.File) location {
	for _, r := range p.section.Relocs {
		if uint64(r.Addr) != p.offset {
			continue
		}
		if r.Type != 0 || r.Len != 3 || r.Pcrel {
			fail("expected an unsigned 64-bit address relocation")
		}
		value := binary.LittleEndian.Uint64(p.data(8))
		var section *macho.Section
		if r.Extern {
			if int(r.Value) >= len(f.Symtab.Syms) {
				fail("bad relocation symbol")
			}
			s := f.Symtab.Syms[r.Value]
			if s.Sect == 0 || int(s.Sect) > len(f.Sections) {
				fail("pointer target has no section")
			}
			section = f.Sections[s.Sect-1]
			value += s.Value
		} else {
			if r.Value == 0 || int(r.Value) > len(f.Sections) {
				fail("bad relocation section")
			}
			section = f.Sections[r.Value-1]
		}
		if value < section.Addr {
			fail("pointer before section")
		}
		return location{section, value - section.Addr}
	}
	fail("missing address relocation")
	return location{}
}

func main() {
	f, err := macho.Open(os.Args[1])
	if err != nil {
		panic(err)
	}
	defer f.Close()
	find := func(name string, width uint64) location {
		for _, s := range f.Symtab.Syms {
			// debug/macho strips the leading underscore on names containing dots.
			if s.Name != "var."+name {
				continue
			}
			if s.Type != 0x0f || s.Sect == 0 || int(s.Sect) > len(f.Sections) {
				fail("invalid global binding: " + name)
			}
			section := f.Sections[s.Sect-1]
			if section.Name != "__data" || section.Seg != "__DATA" || s.Value < section.Addr || (width > 1 && s.Value%8 != 0) {
				fail("invalid global placement: " + name)
			}
			p := location{section, s.Value - section.Addr}
			p.data(width)
			return p
		}
		fail("missing global: " + name)
		return location{}
	}
	for name, value := range map[string]int64{"DataInteger": -17, "DataAdd": 42, "DataSubtract": -25, "DataMultiply": 63, "DataDivide": -5, "DataRemainder": -2, "DataAnd": 5, "DataOr": 19, "DataXor": 26, "DataLeft": 96, "DataRight": -4, "DataMinimum": math.MinInt64, "DataWide": -1, "DataNamed": 7, "DataNamedExpression": 48, "DataNamedQualified": 11, "Initialised": 33} {
		if binary.LittleEndian.Uint64(find(name, 8).data(8)) != uint64(value) {
			fail("integer bits differ: " + name)
		}
	}
	// Float32 globals are rounded and stored by the startup initialiser.
	for name, bits := range map[string]uint64{"DataFloat": math.Float64bits(0.1), "DataFloat32": 0, "DataSubnormal": 1, "DataNegativeZero": 1 << 63} {
		if binary.LittleEndian.Uint64(find(name, 8).data(8)) != bits {
			fail("float bits differ: " + name)
		}
	}
	if find("DataTrue", 1).data(1)[0] != 1 || find("DataFalse", 1).data(1)[0] != 0 || find("DataNamedBool", 1).data(1)[0] != 0 {
		fail("boolean bytes differ")
	}
	for _, b := range find("DataAny", 16).data(16) {
		if b != 0 {
			fail("interface storage is not two zero words")
		}
	}
	stringHeader := find("DataString", 8).pointer(f)
	text := "Blåbær 🍓"
	if binary.LittleEndian.Uint64(stringHeader.data(8)) != 2147483647 || binary.LittleEndian.Uint64(stringHeader.at(16).data(8)) != uint64(len(text)+1) || binary.LittleEndian.Uint64(stringHeader.at(24).data(8)) != uint64(len(text)) {
		fail("managed string header differs")
	}
	if string(stringHeader.at(8).pointer(f).data(uint64(len(text)+1))) != text+"\x00" {
		fail("managed string payload differs")
	}
	if binary.LittleEndian.Uint64(find("DataBytes", 8).data(8)) != 0 {
		fail("default byte-list reference is not nil")
	}
	fmt.Println("global data: scalar bytes, ABI headers, symbols and references passed")
}
