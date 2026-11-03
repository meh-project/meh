package main

import (
	"bufio"
	"fmt"
	"net/netip"
	"os"
	"strconv"
	"strings"
)

// Meh deliberately formats mapped IPv6 with hexadecimal final groups.
func addressString(a netip.Addr) string {
	if a.Is4In6() {
		b := a.As16()
		return fmt.Sprintf("::ffff:%x:%x", uint16(b[12])<<8|uint16(b[13]), uint16(b[14])<<8|uint16(b[15]))
	}
	return a.String()
}

func main() {
	file, err := os.Open(os.Args[1])
	if err != nil {
		panic(err)
	}
	defer file.Close()
	counts := map[string]int{}
	scan := bufio.NewScanner(file)
	for scan.Scan() {
		row := strings.Split(scan.Text(), "\t")
		if len(row) != 4 {
			panic("malformed IP reference row")
		}
		counts[row[0]]++
		switch row[0] {
		case "I":
			address, err := netip.ParseAddr(row[1])
			want := err == nil
			if row[2] != strconv.FormatBool(want) {
				panic("IP acceptance differs: " + row[1])
			}
			if want && row[3] != addressString(address) {
				panic("IP canonical text differs: " + row[1] + " => " + row[3])
			}
		case "C":
			prefix, err := netip.ParsePrefix(row[1])
			if err != nil {
				panic(err)
			}
			want := addressString(prefix.Masked().Addr()) + "/" + strconv.Itoa(prefix.Bits())
			if row[2] != addressString(prefix.Addr()) || row[3] != want {
				panic("CIDR mask differs: " + row[1] + " => " + row[3])
			}
		case "T":
			prefix, err := netip.ParsePrefix(row[1])
			if err != nil {
				panic(err)
			}
			probe, err := netip.ParseAddr(row[2])
			if err != nil {
				panic(err)
			}
			if row[3] != strconv.FormatBool(prefix.Contains(probe)) {
				panic("CIDR containment differs: " + row[1] + " / " + row[2])
			}
		default:
			panic("unknown IP reference row")
		}
	}
	if err := scan.Err(); err != nil {
		panic(err)
	}
	if counts["I"] != 42 || counts["C"] != 291 || counts["T"] != 2910 {
		panic(fmt.Sprintf("wrong reference counts: %v", counts))
	}
	fmt.Println("Go IP reference: 42 literals, 291 masks, 2910 containment checks")
}
