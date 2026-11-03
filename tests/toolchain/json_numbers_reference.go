package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"strconv"
	"strings"
)

func main() {
	file, err := os.Open(os.Args[1])
	if err != nil {
		panic(err)
	}
	defer file.Close()
	scan := bufio.NewScanner(file)
	count := 0
	for scan.Scan() {
		row := strings.SplitN(scan.Text(), "\t", 2)
		if len(row) != 2 {
			panic("malformed reference row")
		}
		want, err := strconv.ParseUint(row[0], 10, 64)
		if err != nil {
			panic(err)
		}
		var got float64
		if err := json.Unmarshal([]byte(row[1]), &got); err != nil {
			panic(err)
		}
		if math.Float64bits(got) != want {
			panic(fmt.Sprintf("row %d: %016x != %016x", count, math.Float64bits(got), want))
		}
		count++
	}
	if err := scan.Err(); err != nil {
		panic(err)
	}
	if count != 374 {
		panic(fmt.Sprintf("expected 374 finite patterns, got %d", count))
	}
	fmt.Printf("Go JSON reference: %d exact finite patterns\n", count)
}
