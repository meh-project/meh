package main

import (
	"debug/dwarf"
	"fmt"
)

func printRanges(d *dwarf.Data) {
	r := d.Reader()
	for {
		e, err := r.Next()
		if err != nil {
			panic(err)
		}
		if e == nil {
			break
		}
		if e.Tag == 0 || e.AttrField(dwarf.AttrRanges) == nil {
			continue
		}
		ranges, err := d.Ranges(e)
		if err != nil {
			panic(err)
		}
		for _, pair := range ranges {
			fmt.Printf("G %d %d %d %d\n", e.Offset, dwarf.AttrRanges, pair[0], pair[1])
		}
	}
}
