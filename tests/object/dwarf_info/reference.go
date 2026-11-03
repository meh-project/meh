// Produce canonical DIEs using Go's independent DWARF reader.
package main

import (
	"debug/dwarf"
	"debug/elf"
	"debug/macho"
	"encoding/hex"
	"fmt"
	"os"
)

func readDWARF(path string) (*dwarf.Data, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	var magic [4]byte
	_, err = file.ReadAt(magic[:], 0)
	file.Close()
	if err != nil {
		return nil, err
	}
	if string(magic[:]) == "\x7fELF" {
		f, err := elf.Open(path)
		if err != nil {
			return nil, err
		}
		defer f.Close()
		return f.DWARF()
	}
	f, err := macho.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	return f.DWARF()
}

func main() {
	d, err := readDWARF(os.Args[1])
	if err != nil {
		panic(err)
	}
	if len(os.Args) > 2 && os.Args[2] == "lines" {
		printLines(d)
		return
	}
	if len(os.Args) > 2 && os.Args[2] == "lists" {
		printRanges(d)
		return
	}
	r := d.Reader()
	unit, index := -1, 0
	var parents []int
	for {
		e, err := r.Next()
		if err != nil {
			panic(err)
		}
		if e == nil {
			break
		}
		if e.Tag == 0 {
			parents = parents[:len(parents)-1]
			continue
		}
		if len(parents) == 0 {
			unit++
			index = 0
		}
		parent := -1
		if len(parents) > 0 {
			parent = parents[len(parents)-1]
		}
		fmt.Printf("D %d %d %d %d %d %t\n", unit, index, e.Offset, e.Tag, parent, e.Children)
		for _, a := range e.Field {
			kind, value := "number", ""
			switch v := a.Val.(type) {
			case string:
				kind, value = "string", hex.EncodeToString([]byte(v))
			case []byte:
				kind, value = "block", hex.EncodeToString(v)
			case bool:
				kind, value = "flag", fmt.Sprint(v)
			case dwarf.Offset:
				kind, value = "reference", fmt.Sprint(v)
			case uint64:
				value = fmt.Sprint(v)
			case int64:
				value = fmt.Sprint(v)
			default:
				panic(fmt.Sprintf("unexpected DWARF value %T", v))
			}
			fmt.Printf("A %d %d %d %s %s\n", unit, index, a.Attr, kind, value)
		}
		if e.Children {
			parents = append(parents, index)
		}
		index++
	}
}
