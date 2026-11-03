package main

import (
	"bytes"
	"compress/gzip"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

// A failed extra read proves visibility without timing or pipe scheduling.
type prefixReader struct {
	data   []byte
	beyond bool
}

func (r *prefixReader) Read(dst []byte) (int, error) {
	if len(r.data) == 0 {
		r.beyond = true
		return 0, errors.New("requested bytes beyond flushed prefix")
	}
	n := copy(dst, r.data)
	r.data = r.data[n:]
	return n, nil
}

func main() {
	for index, first := range []string{"hello", strings.Repeat("abc", 100)} {
		second := " world"
		if index == 1 {
			second = "defdef"
		}
		for _, suffix := range []string{"first", "repeat", "second", "full"} {
			path := filepath.Join(os.Args[1], fmt.Sprintf("case%d.%s", index, suffix))
			data, err := os.ReadFile(path)
			if err != nil {
				panic(err)
			}
			input := &prefixReader{data: data}
			var source io.Reader = input
			if suffix == "full" {
				source = bytes.NewReader(data)
			}
			reader, err := gzip.NewReader(source)
			if err != nil {
				panic(err)
			}
			expected := first
			if suffix == "second" || suffix == "full" {
				expected += second
			}
			var actual []byte
			if suffix == "full" {
				actual, err = io.ReadAll(reader)
			} else {
				actual = make([]byte, len(expected))
				_, err = io.ReadFull(reader, actual)
				if input.beyond {
					panic(path + ": flush required more input")
				}
			}
			if err != nil || !bytes.Equal(actual, []byte(expected)) {
				panic(fmt.Sprintf("%s: %q %v", path, actual, err))
			}
			if err = reader.Close(); err != nil {
				panic(err)
			}
		}
	}
	fmt.Println("Go gzip reader: flushed input is visible before further writes or close")
}
