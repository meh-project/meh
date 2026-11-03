package main

import (
	"bytes"
	"compress/flate"
	"compress/gzip"
	"hash/crc32"
	"io"
	"os"
	"path/filepath"
)

func save(name string, data []byte) {
	if err := os.WriteFile(filepath.Join(os.Args[1], name), data, 0600); err != nil {
		panic(err)
	}
}

func member(plain []byte, metadata bool) []byte {
	var out bytes.Buffer
	writer, err := gzip.NewWriterLevel(&out, gzip.NoCompression)
	if err != nil {
		panic(err)
	}
	if metadata {
		writer.Name = "audit"
		writer.Comment = "boundary"
		writer.Extra = []byte{1, 2, 3}
	}
	if _, err = writer.Write(plain); err != nil {
		panic(err)
	}
	if err = writer.Close(); err != nil {
		panic(err)
	}
	encoded := out.Bytes()
	if metadata {
		// Add RFC 1952 FHCRC independently; Go's reader validates it below.
		const end = 10 + 2 + 3 + 6 + 9
		encoded[3] |= 2
		checksum := crc32.ChecksumIEEE(encoded[:end])
		encoded = append(append(append([]byte{}, encoded[:end]...), byte(checksum), byte(checksum>>8)), encoded[end:]...)
	}
	return encoded
}

func main() {
	plain := []byte("boundary payload")
	stored := member(plain, false)
	metadata := member(plain, true)
	for name, data := range map[string][]byte{"empty": member(nil, false), "stored": stored, "metadata": metadata, "concat": append(append([]byte{}, stored...), metadata...)} {
		reader, err := gzip.NewReader(bytes.NewReader(data))
		if err != nil {
			panic(err)
		}
		decoded, err := io.ReadAll(reader)
		if err != nil {
			panic(err)
		}
		if err = reader.Close(); err != nil {
			panic(err)
		}
		save(name+".gz", data)
		save(name+".plain", decoded)
	}
	var raw bytes.Buffer
	writer, err := flate.NewWriter(&raw, flate.NoCompression)
	if err != nil {
		panic(err)
	}
	if _, err = writer.Write(plain); err != nil {
		panic(err)
	}
	if err = writer.Close(); err != nil {
		panic(err)
	}
	save("raw.flate", raw.Bytes())
	save("raw.plain", plain)
}
