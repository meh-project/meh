package main

import (
	"bytes"
	"debug/macho"
	"encoding/binary"
	"fmt"
	"os"
	"reflect"
	"strconv"
	"strings"
)

func fail(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "ARM64 unwind: "+format+"\n", args...)
	os.Exit(1)
}

type state struct {
	Offset uint64
	Rules  string
}
type frame struct {
	Size uint64
	Rows []state
}

func hex(value string) uint64 {
	n, err := strconv.ParseUint(value, 16, 64)
	if err != nil {
		fail("invalid hexadecimal address: %v", err)
	}
	return n
}

func frames(path string) []frame {
	output, err := os.ReadFile(path + ".eh.txt")
	if err != nil {
		fail("decode %s: %v\n%s", path, err, output)
	}
	text := string(output)
	for _, field := range []string{"Version:               1", `Augmentation:          "zR"`, "Code alignment factor: 1", "Data alignment factor: -8", "Return address column: 30", "Augmentation data:     10"} {
		if !strings.Contains(text, field) {
			fail("missing CIE %q in %s", field, path)
		}
	}
	var result []frame
	var base uint64
	for _, line := range strings.Split(text, "\n") {
		if strings.Contains(line, " FDE ") {
			_, addresses, ok := strings.Cut(line, " pc=")
			start, end, valid := strings.Cut(strings.TrimSpace(addresses), "...")
			if !ok || !valid {
				fail("invalid FDE addresses in %s", path)
			}
			base = hex(start)
			result = append(result, frame{Size: hex(end) - base})
		}
		if trimmed := strings.TrimSpace(line); strings.HasPrefix(trimmed, "0x") && strings.Contains(trimmed, ": CFA=") {
			address, rules, _ := strings.Cut(trimmed, ": ")
			if len(result) == 0 {
				fail("state before FDE in %s", path)
			}
			last := &result[len(result)-1]
			last.Rows = append(last.Rows, state{Offset: hex(strings.TrimPrefix(address, "0x")) - base, Rules: rules})
		}
	}
	return result
}

func symbol(f *macho.File, name string) uint64 {
	if f.Symtab != nil {
		for _, s := range f.Symtab.Syms {
			if s.Name == name {
				return s.Value
			}
		}
	}
	fail("missing symbol %s", name)
	return 0
}

func target(f *macho.File, r macho.Reloc) string {
	if r.Scattered || !r.Extern || f.Symtab == nil || int(r.Value) >= len(f.Symtab.Syms) {
		fail("invalid external relocation: %+v", r)
	}
	return f.Symtab.Syms[r.Value].Name
}

func attributes(f *macho.File, path string) {
	compact := f.Section("__compact_unwind")
	eh := f.Section("__eh_frame")
	if compact == nil || compact.Seg != "__LD" || compact.Flags != 0x02000000 || compact.Align != 3 || compact.Size != 4*32 {
		fail("compact attributes in %s: %+v", path, compact)
	}
	if eh == nil || eh.Seg != "__TEXT" || eh.Flags != 0x6800000b || eh.Align != 3 {
		fail("EH attributes in %s: %+v", path, eh)
	}
	data, err := compact.Data()
	if err != nil {
		fail("read compact: %v", err)
	}
	names := []string{"_unwind_probe_16", "_unwind_probe_4112", "_unwind_probe_32752", "_unwind_probe_unused"}
	lengths := []uint32{36, 44, 48, 36}
	if len(compact.Relocs) != len(names) {
		fail("compact relocation coverage in %s", path)
	}
	for i, name := range names {
		at := uint32(i * 32)
		start := symbol(f, name)
		if i == 1 {
			start += 4 // A guard prefix lies outside this function's unwind range.
		}
		if binary.LittleEndian.Uint32(data[at+8:]) != lengths[i] || binary.LittleEndian.Uint32(data[at+12:]) != 0x03000000 || binary.LittleEndian.Uint64(data[at+16:]) != 0 || binary.LittleEndian.Uint64(data[at+24:]) != 0 {
			fail("compact entry %d in %s", i, path)
		}
		found := false
		for _, r := range compact.Relocs {
			if r.Addr != at {
				continue
			}
			address := binary.LittleEndian.Uint64(data[at:])
			if r.Extern {
				address += symbol(f, target(f, r))
			} else if !r.Scattered && r.Value > 0 && int(r.Value) <= len(f.Sections) {
				address += f.Sections[r.Value-1].Addr
			} else {
				fail("invalid compact relocation target in %s: %+v", path, r)
			}
			if r.Type != 0 || r.Len != 3 || r.Pcrel || address != start {
				fail("compact relocation %d in %s: %+v", i, path, r)
			}
			found = true
		}
		if !found {
			fail("missing compact relocation %d in %s", i, path)
		}
	}
}

func typedRelocations(f *macho.File, path string) {
	anchor := false
	for _, s := range f.Symtab.Syms {
		if s.Name == "meh.eh_frame" {
			if s.Type&0x0f != 0x0e || s.Sect == 0 || f.Sections[s.Sect-1].Name != "__eh_frame" {
				fail("EH anchor must be a local section symbol in %s", path)
			}
			anchor = true
		}
	}
	if !anchor {
		fail("missing EH section anchor in %s", path)
	}
	relocations := f.Section("__eh_frame").Relocs
	if len(relocations) != 8 {
		fail("expected four EH subtractor pairs in %s, got %d", path, len(relocations))
	}
	seen := map[string]bool{}
	for i := 0; i < len(relocations); i += 2 {
		a, b := relocations[i], relocations[i+1]
		if a.Type != 1 || b.Type != 0 || a.Len != 3 || b.Len != 3 || a.Addr != b.Addr || a.Pcrel || b.Pcrel || target(f, a) != "meh.eh_frame" {
			fail("EH subtractor order/width in %s: %+v %+v", path, a, b)
		}
		name := target(f, b)
		if seen[name] || !strings.HasPrefix(name, "_unwind_probe_") {
			fail("EH coverage in %s: %s", path, name)
		}
		seen[name] = true
	}
}

func main() {
	if len(os.Args) != 6 {
		fail("usage: NATIVE GENERATED_APPLE GENERATED_LLVM REFERENCE_APPLE REFERENCE_LLVM")
	}
	expected := []frame{
		{36, []state{{0, "CFA=WSP"}, {4, "CFA=WSP+16"}, {16, "CFA=W29+16: W29=[CFA-16], W30=[CFA-8]"}}},
		{44, []state{{0, "CFA=WSP"}, {8, "CFA=WSP+4112"}, {20, "CFA=W29+16: W29=[CFA-16], W30=[CFA-8]"}}},
		{48, []state{{0, "CFA=WSP"}, {8, "CFA=WSP+32752"}, {24, "CFA=W29+16: W29=[CFA-16], W30=[CFA-8]"}}},
		{36, []state{{0, "CFA=WSP"}, {4, "CFA=WSP+32"}, {16, "CFA=W29+16: W29=[CFA-16], W30=[CFA-8]"}}},
	}
	var code []byte
	for index, path := range os.Args[1:] {
		f, err := macho.Open(path)
		if err != nil {
			fail("open %s: %v", path, err)
		}
		attributes(f, path)
		if index < 3 {
			typedRelocations(f, path)
		}
		text, err := f.Section("__text").Data()
		if err != nil {
			fail("read code: %v", err)
		}
		if index == 0 {
			code = text
		} else if !bytes.Equal(code, text) {
			fail("instruction bytes differ in %s", path)
		}
		actual := frames(path)
		if !reflect.DeepEqual(actual, expected) {
			fail("CFI states in %s:\nactual: %+v\nexpected: %+v", path, actual, expected)
		}
		f.Close()
	}
	fmt.Println("ARM64 unwind: prologue states, code bytes, section attributes and relocation shapes passed")
}
