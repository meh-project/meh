package main

import (
	"debug/dwarf"
	"encoding/hex"
	"fmt"
	"io"
)

func printLines(d *dwarf.Data) {
	r := d.Reader()
	unit, index := -1, 0
	var line *dwarf.LineReader
	var files []*dwarf.LineFile
	for {
		e, err := r.Next()
		if err != nil {
			panic(err)
		}
		if e == nil {
			break
		}
		if e.Tag == 0 {
			continue
		}
		if e.Tag == dwarf.TagCompileUnit {
			unit++
			index = 0
			if offset, ok := e.Val(dwarf.AttrStmtList).(int64); ok {
				directory, _ := e.Val(dwarf.AttrCompDir).(string)
				fmt.Printf("T %d %d %s\n", unit, offset, hex.EncodeToString([]byte(directory)))
			}
			line, err = d.LineReader(e)
			if err != nil {
				panic(err)
			}
			files = nil
			if line != nil {
				for {
					var row dwarf.LineEntry
					err := line.Next(&row)
					if err == io.EOF {
						break
					}
					if err != nil {
						panic(err)
					}
					file := -1
					for i, f := range line.Files() {
						if f != nil && f == row.File {
							file = i
							break
						}
					}
					if row.EndSequence {
						fmt.Printf("E %d %d\n", unit, row.Address)
					} else {
						fmt.Printf("L %d %d %d %d %d %d %t %t %t %t %d %d\n", unit, row.Address, row.OpIndex, file, row.Line, row.Column, row.IsStmt, row.BasicBlock, row.PrologueEnd, row.EpilogueBegin, row.ISA, row.Discriminator)
					}
				}
				files = line.Files()
				for i, f := range files {
					if f != nil {
						fmt.Printf("F %d %d %d %d %s\n", unit, i, f.Mtime, f.Length, hex.EncodeToString([]byte(f.Name)))
					}
				}
			}
		}
		for _, a := range e.Field {
			if a.Attr != dwarf.AttrDeclFile && a.Attr != dwarf.AttrCallFile {
				continue
			}
			file := a.Val.(int64)
			if file < 0 || file >= int64(len(files)) {
				panic("source file index out of range")
			}
			if f := files[file]; f != nil && f.Name != "" {
				fmt.Printf("R %d %d %d %d %s\n", unit, index, a.Attr, file, hex.EncodeToString([]byte(f.Name)))
			}
		}
		index++
	}
}
