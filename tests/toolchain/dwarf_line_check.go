package main

import (
	"debug/dwarf"
	"debug/macho"
	"encoding/binary"
	"fmt"
	"io"
	"os"
	"reflect"
	"strconv"
	"strings"
)

type row struct {
	Address uint64
	File    string
	Line    int
	Column  int
	IsStmt  bool
	End     bool
}

func fatal(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "DWARF lines: "+format+"\n", args...)
	os.Exit(1)
}

func decode(path string) (*dwarf.LineReader, []row) {
	f, err := macho.Open(path)
	if err != nil {
		fatal("open: %v", err)
	}
	defer f.Close()
	section := f.Section("__debug_line")
	if section == nil || section.Seg != "__DWARF" || section.Flags != 0x02000000 {
		fatal("missing typed line section or wrong attributes")
	}
	line, err := section.Data()
	if err != nil {
		fatal("read lines: %v", err)
	}
	if len(line) < 6 || binary.LittleEndian.Uint16(line[4:]) != 4 {
		fatal("expected DWARF 4")
	}
	// Resolve the standard Mach-O UNSIGNED address relocations independently,
	// before passing the line program to Go's DWARF decoder.
	for _, r := range section.Relocs {
		if r.Type != 0 || r.Len != 3 || r.Pcrel || r.Scattered || uint64(r.Addr)+8 > uint64(len(line)) {
			fatal("unsupported line relocation: %+v", r)
		}
		var address uint64
		if r.Extern {
			if f.Symtab == nil || int(r.Value) >= len(f.Symtab.Syms) {
				fatal("invalid relocation symbol")
			}
			address = f.Symtab.Syms[r.Value].Value
		} else {
			if r.Value == 0 || int(r.Value) > len(f.Sections) {
				fatal("invalid relocation section")
			}
			address = f.Sections[r.Value-1].Addr
		}
		binary.LittleEndian.PutUint64(line[r.Addr:], binary.LittleEndian.Uint64(line[r.Addr:])+address)
	}
	// One minimal DWARF 4 compile unit referring to line table offset zero.
	abbrev := []byte{1, 0x11, 0, 0x10, 0x17, 0, 0, 0}
	info := []byte{12, 0, 0, 0, 4, 0, 0, 0, 0, 0, 8, 1, 0, 0, 0, 0}
	d, err := dwarf.New(abbrev, nil, nil, info, line, nil, nil, nil)
	if err != nil {
		fatal("decode DWARF: %v", err)
	}
	unit, err := d.Reader().Next()
	if err != nil {
		fatal("read unit: %v", err)
	}
	reader, err := d.LineReader(unit)
	if err != nil || reader == nil {
		fatal("line reader: %v", err)
	}
	var rows []row
	for {
		var entry dwarf.LineEntry
		if err := reader.Next(&entry); err == io.EOF {
			break
		} else if err != nil {
			fatal("decode row: %v", err)
		}
		r := row{Address: entry.Address, End: entry.EndSequence}
		if !r.End {
			if entry.File == nil {
				fatal("row has no source file")
			}
			r.File, r.Line = entry.File.Name, entry.Line
			r.Column, r.IsStmt = entry.Column, entry.IsStmt
		}
		rows = append(rows, r)
	}
	return reader, rows
}

func checkSources(path string, locations []string) {
	f, err := macho.Open(path)
	if err != nil {
		fatal("open source debug data: %v", err)
	}
	defer f.Close()
	d, err := f.DWARF()
	if err != nil {
		fatal("decode source debug data: %v", err)
	}
	wanted := make(map[string]bool)
	for _, location := range locations {
		wanted[location] = false
	}
	units := d.Reader()
	for {
		unit, err := units.Next()
		if err != nil {
			fatal("read source unit: %v", err)
		}
		if unit == nil {
			break
		}
		if unit.Tag != dwarf.TagCompileUnit {
			continue
		}
		reader, err := d.LineReader(unit)
		if err != nil || reader == nil {
			fatal("source line reader: %v", err)
		}
		for {
			var entry dwarf.LineEntry
			if err := reader.Next(&entry); err == io.EOF {
				break
			} else if err != nil {
				fatal("decode source line: %v", err)
			}
			if entry.EndSequence || entry.File == nil {
				continue
			}
			for location := range wanted {
				at := strings.LastIndexByte(location, ':')
				if at < 0 {
					fatal("invalid source location: %s", location)
				}
				line, err := strconv.Atoi(location[at+1:])
				if err != nil {
					fatal("invalid source line: %s", location)
				}
				if entry.File.Name == location[:at] && entry.Line == line {
					wanted[location] = true
				}
			}
		}
	}
	for location, found := range wanted {
		if !found {
			fatal("source row missing: %s", location)
		}
	}
	fmt.Println("DWARF lines: main and imported source rows decoded")
}

func main() {
	if len(os.Args) >= 4 && os.Args[1] == "--source" {
		checkSources(os.Args[2], os.Args[3:])
		return
	}
	if len(os.Args) != 4 {
		fatal("usage: CHECK GENERATED FIRST_REFERENCE SECOND_REFERENCE")
	}
	reader, actual := decode(os.Args[1])
	_, first := decode(os.Args[2])
	_, second := decode(os.Args[3])
	for i := range second {
		second[i].Address += 28
	}
	expected := append(first, second...)
	known := []row{
		{Address: 0, File: "/tmp/line source/Blå main.meh", Line: 300, IsStmt: true},
		{Address: 4, File: "/tmp/line source/helpers.meh", Line: 4, IsStmt: true},
		{Address: 8, File: "source129.meh", Line: 100000, IsStmt: true},
		{Address: 12, End: true},
		{Address: 28, File: "/tmp/line source/helpers.meh", Line: 20, IsStmt: true},
		{Address: 32, File: "/tmp/line source/Blå main.meh", Line: 8, IsStmt: true},
		{Address: 36, End: true},
	}
	if !reflect.DeepEqual(actual, expected) || !reflect.DeepEqual(actual, known) {
		fatal("row mismatch\nactual: %#v\nreference: %#v\nexpected: %#v", actual, expected, known)
	}
	for _, address := range []uint64{12, 16, 27, 36} {
		reader.Reset()
		var entry dwarf.LineEntry
		if err := reader.SeekPC(address, &entry); err != dwarf.ErrUnknownPC {
			fatal("function gap/end %#x attributed to %+v (%v)", address, entry, err)
		}
	}
	fmt.Println("DWARF lines: decoded files, signed deltas, large file/line operands, sequence ends and function gaps passed")
}
