package main

import (
	"bufio"
	"encoding/hex"
	"fmt"
	"net/netip"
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
	counts := map[string]int{}
	failures := 0
	scan := bufio.NewScanner(file)
	for scan.Scan() {
		row := strings.Split(scan.Text(), "\t")
		if len(row) != 4 || (row[0] != "4" && row[0] != "6") {
			panic("malformed socket reference row")
		}
		counts[row[0]]++
		address, err := netip.ParseAddr(row[1])
		accepted := err == nil && ((row[0] == "4" && address.Is4()) || (row[0] == "6" && address.Is6()))
		encoded := ""
		if accepted {
			encoded = hex.EncodeToString(address.AsSlice())
		}
		if row[2] != strconv.FormatBool(accepted) || row[3] != encoded {
			fmt.Printf("IPv%s %q: want %t %q; got %s %q\n", row[0], row[1], accepted, encoded, row[2], row[3])
			failures++
		}
	}
	if err := scan.Err(); err != nil {
		panic(err)
	}
	if counts["4"] != 66 || counts["6"] != 66 {
		panic(fmt.Sprintf("wrong socket reference counts: %v", counts))
	}
	if failures != 0 {
		fmt.Printf("FAIL Go socket reference: %d of 132 vectors differ\n", failures)
		os.Exit(1)
	}
	fmt.Println("Go socket reference: 132 literal and address-byte vectors")
}
