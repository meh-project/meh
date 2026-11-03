package main

import (
	"encoding/binary"
	"fmt"
	"math"
	"math/big"
	"math/rand"
	"os"
	"strconv"
	"strings"
)

// Force assembler floating-token grammar without changing the decimal value.
// Bare integers/leading zeroes can otherwise select integer or octal tokens.
func assemblyDecimal(text string) string {
	sign := ""
	if text[0] == '-' || text[0] == '+' {
		sign, text = text[:1], text[1:]
	}
	exponent := ""
	if at := strings.IndexAny(text, "eE"); at >= 0 {
		text, exponent = text[:at], text[at:]
	}
	text = strings.TrimLeft(text, "0")
	if text == "" || text[0] == '.' {
		text = "0" + text
	}
	if !strings.Contains(text, ".") {
		text += ".0"
	}
	return sign + text + exponent
}

func compilerFixture(values []string, native bool) string {
	var out strings.Builder
	out.WriteString("@unsafe\nfn check(value:float64, expected:uint64, row:int64)\n{\n\taddress = rawAlloc(8)\n\trawStore(address, uint64(0), value)\n\tactual = rawLoadU64(address, 0)\n\trawFree(address)\n\tif actual != expected { eprintln(\"float constant mismatch at {}: {} != {}\", row, actual, expected); exit(1) }\n}\n")
	count := 0
	for i, text := range values {
		value, _ := strconv.ParseFloat(text, 64)
		// LLVM's IR reader rejects underflowing/overflowing decimals. Keep
		// this control to normal values; native output checks the full corpus.
		if !native && (math.IsInf(value, 0) || math.Float64bits(value)&0x7ff0000000000000 == 0 || strings.Contains(text, "99999999999999999999")) {
			continue
		}
		if count%32 == 0 {
			fmt.Fprintf(&out, "fn group%d()\n{\n", count/32)
		}
		literal := strings.TrimPrefix(assemblyDecimal(text), "+")
		if strings.HasSuffix(literal, ".") {
			literal += "0"
		}
		literal = strings.ReplaceAll(literal, ".e", ".0e")
		literal = strings.ReplaceAll(literal, ".E", ".0E")
		fmt.Fprintf(&out, "\tcheck(%s, uint64(0x%016x), %d)\n", literal, math.Float64bits(value), i)
		count++
		if count%32 == 0 {
			out.WriteString("}\n")
		}
	}
	if count%32 != 0 {
		out.WriteString("}\n")
	}
	out.WriteString("fn main()\n{\n")
	for group := 0; group < (count+31)/32; group++ {
		fmt.Fprintf(&out, "\tgroup%d()\n", group)
	}
	fmt.Fprintf(&out, "\tprintln(\"float constants: %d cases passed\")\n}\n", count)
	return out.String()
}

func main() {
	values := []string{"0", "-0", "+0.0", ".5", "1.", "1e0", "0.1", "-3.141592653589793238462643383279", "9007199254740993", "1e99999999999999999999", "-1e-99999999999999999999", "0e99999999999999999999", "2.2250738585072014e-308", "4.9406564584124654e-324", "1.7976931348623157e308", "1.7976931348623159e308"}
	// Exact adjacent-value midpoints and decimal perturbations around them.
	words := []uint64{0, 1, 2, 0x000ffffffffffffe, 0x000fffffffffffff, 0x0010000000000000, 0x3fefffffffffffff, 0x3ff0000000000000, 0x3ff0000000000001, 0x7feffffffffffffe}
	for exponent := uint64(1); exponent < 2047; exponent += 97 {
		words = append(words, exponent<<52, exponent<<52|0xfffffffffffff)
	}
	delta := new(big.Rat).SetFrac(big.NewInt(1), new(big.Int).Exp(big.NewInt(10), big.NewInt(1101), nil))
	for _, word := range words {
		a := new(big.Rat).SetFloat64(math.Float64frombits(word))
		b := new(big.Rat).SetFloat64(math.Float64frombits(word + 1))
		mid := new(big.Rat).Quo(new(big.Rat).Add(a, b), big.NewRat(2, 1))
		for _, v := range []*big.Rat{new(big.Rat).Sub(mid, delta), mid, new(big.Rat).Add(mid, delta)} {
			text := v.FloatString(1101)
			values = append(values, text, "-"+text)
		}
	}
	overflow := new(big.Int).Sub(new(big.Int).Lsh(big.NewInt(1), 1024), new(big.Int).Lsh(big.NewInt(1), 970))
	for _, offset := range []int64{-1, 0, 1} {
		text := new(big.Int).Add(overflow, big.NewInt(offset)).String() + ".0"
		values = append(values, text, "-"+text)
	}
	rng := rand.New(rand.NewSource(74))
	for i := 0; i < 1200; i++ {
		digits := make([]byte, 1+rng.Intn(120))
		for j := range digits {
			digits[j] = byte('0' + rng.Intn(10))
		}
		point := rng.Intn(len(digits) + 1)
		text := string(digits[:point]) + "." + string(digits[point:]) + "e" + strconv.Itoa(rng.Intn(900)-450)
		if rng.Intn(2) == 0 {
			text = "-" + text
		}
		values = append(values, text)
	}
	values = append(values, "0."+strings.Repeat("0", 3000)+"1e3001", "1"+strings.Repeat("0", 3000)+"e-3000")
	data := make([]byte, len(values)*8)
	assembly := make([]string, len(values))
	for i, text := range values {
		value, err := strconv.ParseFloat(text, 64)
		if err != nil && !math.IsInf(value, 0) {
			panic(err)
		}
		binary.LittleEndian.PutUint64(data[i*8:], math.Float64bits(value))
		assembly[i] = assemblyDecimal(text)
	}
	if err := os.WriteFile(os.Args[1]+".txt", []byte(strings.Join(values, "\n")), 0600); err != nil {
		panic(err)
	}
	if err := os.WriteFile(os.Args[1]+".bin", data, 0600); err != nil {
		panic(err)
	}
	if err := os.WriteFile(os.Args[1]+".s", []byte(".section __DATA,__data\n.double "+strings.Join(assembly, "\n.double ")+"\n"), 0600); err != nil {
		panic(err)
	}
	for name, native := range map[string]bool{"native": true, "llvm": false} {
		if err := os.WriteFile(os.Args[1]+"."+name+".meh", []byte(compilerFixture(values, native)), 0600); err != nil {
			panic(err)
		}
	}
	fmt.Printf("decimal binary64: generated %d independent reference cases\n", len(values))
}
