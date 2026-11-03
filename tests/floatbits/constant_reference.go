package main

import (
	"fmt"
	"math"
	"os"
	"path/filepath"
	"strings"
)

func main() {
	root := os.Args[1]
	if err := os.MkdirAll(filepath.Join(root, "model"), 0755); err != nil {
		panic(err)
	}
	if err := os.WriteFile(filepath.Join(root, "model", "model.meh"), []byte("@mod model\nconst Base:float64 = 0.5 + 0.25\n"), 0644); err != nil {
		panic(err)
	}
	a, b := float64(0.1), float64(0.2)
	cases := []struct {
		typ, expression string
		value           float64
	}{
		{"float64", "0.0 + 1.25", 1.25},
		{"float64", "(2 + 0.25) * 3.0", 6.75},
		{"float64", "-((0.1 + 0.2) / 3.0)", -(a + b) / 3},
		{"float64", "0.1 + 0.2", a + b},
		{"", "float64(float32(16777217.0))", 16777216},
		{"", "float32(0.1) + float32(0.2)", float64(float32(a)) + float64(float32(b))},
		{"float32", "0.1", float64(float32(a))},
		{"", "float64(uint64(18446744073709551615))", float64(^uint64(0))},
		{"", "float64(int8(255))", -1},
		{"", "float64(int64(-3.75))", -3},
		{"", "float64(uint16(-1))", 65535},
		{"float64", "0.0 / -1.0", math.Copysign(0, -1)},
		{"float64", "1e308 * 2.0", math.Inf(1)},
		{"float64", "4.9406564584124654e-324 / 2.0", 0},
		{"float64", "Forward", 3.25},
		{"float64", "Rounded + 1.0", 16777217},
		{"float64", "5 / 2", 2},
		{"float64", "-0.0", math.Copysign(0, -1)},
		{"", "Captured", 16777216},
		{"", "NarrowGlobal", float64(float32(a))},
	}
	var source strings.Builder
	source.WriteString("@inc ./model\nconst Forward:float64 = Later + model.Base\nconst Later:float64 = 2.5\nconst Rounded:float32 = 16777217.0\nmut Captured:float64 = Rounded\nmut NarrowGlobal:float32 = 0.1\n")
	for i, row := range cases {
		if row.typ != "" {
			fmt.Fprintf(&source, "const Value%d:%s = %s\n", i, row.typ, row.expression)
		}
	}
	source.WriteString("@unsafe\nfn check(value:float64, expected:uint64, row:int64)\n{\n\tstorage = rawAlloc(8)\n\trawStore(storage, uint64(0), value)\n\tactual = rawLoadU64(storage, 0)\n\trawFree(storage)\n\tif actual != expected { eprintln(\"constant row {}: {} != {}\", row, actual, expected); exit(1) }\n}\nfn main()\n{\n")
	for i, row := range cases {
		expression := fmt.Sprintf("Value%d", i)
		if row.typ == "" {
			expression = row.expression
		}
		fmt.Fprintf(&source, "\tcheck(%s, uint64(0x%016x), %d)\n", expression, math.Float64bits(row.value), i)
	}
	fmt.Fprintf(&source, "\tprintln(\"floating constant expressions: %d cases passed\")\n}\n", len(cases))
	if err := os.WriteFile(filepath.Join(root, "main.meh"), []byte(source.String()), 0644); err != nil {
		panic(err)
	}
}
