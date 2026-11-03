package main

import (
	"bytes"
	"debug/dwarf"
	"debug/macho"
	"fmt"
	"os"
	"reflect"
	"strings"
)

func fail(message string) {
	fmt.Fprintln(os.Stderr, "DWARF data: "+message)
	os.Exit(1)
}

func relocations(f *macho.File, section *macho.Section) []string {
	var result []string
	for _, r := range section.Relocs {
		target := "absolute"
		if r.Extern {
			if f.Symtab == nil || int(r.Value) >= len(f.Symtab.Syms) {
				fail("invalid relocation symbol")
			}
			target = f.Symtab.Syms[r.Value].Name
		} else if r.Value != 0 {
			if int(r.Value) > len(f.Sections) {
				fail("invalid relocation section")
			}
			s := f.Sections[r.Value-1]
			target = s.Seg + "/" + s.Name
		}
		result = append(result, fmt.Sprintf("%d:%d:%d:%t:%t:%s", r.Addr, r.Type, r.Len, r.Pcrel, r.Extern, target))
	}
	return result
}

func main() {
	f, err := macho.Open(os.Args[1])
	if err != nil {
		panic(err)
	}
	defer f.Close()
	var baseline *macho.File
	if len(os.Args) > 2 {
		baseline, err = macho.Open(os.Args[2])
		if err != nil {
			panic(err)
		}
		defer baseline.Close()
	}
	for _, name := range []string{"__debug_abbrev", "__debug_str", "__debug_info"} {
		s := f.Section(name)
		if s == nil || s.Seg != "__DWARF" || s.Flags != 0x02000000 {
			fail("missing section or wrong attributes: " + name)
		}
		data, err := s.Data()
		if err != nil {
			panic(err)
		}
		if baseline != nil {
			old := baseline.Section(name)
			if old == nil {
				fail("missing baseline section: " + name)
			}
			expected, err := old.Data()
			if err != nil {
				panic(err)
			}
			if !bytes.Equal(data, expected) || old.Flags != s.Flags || !reflect.DeepEqual(relocations(f, s), relocations(baseline, old)) {
				fail("baseline bytes/attributes/relocations differ: " + name)
			}
		}
	}
	d, err := f.DWARF()
	if err != nil {
		panic(err)
	}
	reader := d.Reader()
	functions := make(map[string]bool)
	units := 0
	for {
		entry, err := reader.Next()
		if err != nil {
			panic(err)
		}
		if entry == nil {
			break
		}
		if entry.Tag == dwarf.TagCompileUnit {
			units++
			producer, _ := entry.Val(dwarf.AttrProducer).(string)
			name, _ := entry.Val(dwarf.AttrName).(string)
			if producer != "mehc Darwin/arm64" || !strings.HasSuffix(name, "main.meh") {
				fail("compile-unit strings differ")
			}
			lines, err := d.LineReader(entry)
			if err != nil || lines == nil {
				fail("missing line table")
			}
			files := make(map[string]bool)
			for _, file := range lines.Files() {
				if file != nil {
					for _, suffix := range []string{"main.meh", "helpers.meh"} {
						if strings.HasSuffix(file.Name, suffix) {
							files[suffix] = true
						}
					}
				}
			}
			if len(files) != 2 {
				fail("line table omits a source file")
			}
		}
		if entry.Tag == dwarf.TagSubprogram {
			name, _ := entry.Val(dwarf.AttrName).(string)
			for _, expected := range []string{"main", "DebugFlow", "ImportedDebugValue"} {
				if name == expected || strings.HasSuffix(name, "."+expected) {
					functions[expected] = true
				}
			}
			file, _ := entry.Val(dwarf.AttrDeclFile).(int64)
			line, _ := entry.Val(dwarf.AttrDeclLine).(int64)
			low, lowOK := entry.Val(dwarf.AttrLowpc).(uint64)
			size, sizeOK := entry.Val(dwarf.AttrHighpc).(int64)
			frame, _ := entry.Val(dwarf.AttrFrameBase).([]byte)
			if file <= 0 || line <= 0 || !lowOK || !sizeOK || size <= 0 || low+uint64(size) > f.Section("__text").Size || !bytes.Equal(frame, []byte{0x9c}) {
				fail("invalid subprogram location/range/frame base: " + name)
			}
		}
	}
	if units != 1 || len(functions) != 3 {
		fail("compile unit or expected functions missing")
	}
	fmt.Println("DWARF data: section attributes, units, functions, frame bases and line-table references passed")
}
