package main

import (
	"encoding/json"
	"fmt"
	"os"
	"unicode/utf8"
)

func main() {
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		panic(err)
	}
	if !utf8.Valid(data) {
		panic("Marshal emitted invalid UTF-8")
	}
	var got map[string]string
	if err := json.Unmarshal(data, &got); err != nil {
		panic(err)
	}
	points := []rune{0x7f, 0x80, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff}
	if len(got) != len(points) {
		panic("wrong reference size")
	}
	for _, point := range points {
		text := string(point)
		if got[text] != text {
			panic(fmt.Sprintf("changed Unicode point U+%04X", point))
		}
	}
	fmt.Println("Go JSON reference: 9 Unicode keys and strings preserved")
}
