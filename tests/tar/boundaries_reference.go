package main

import (
	"archive/tar"
	"bytes"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func save(dir, name string, data []byte) {
	if err := os.WriteFile(filepath.Join(dir, name), data, 0600); err != nil {
		panic(err)
	}
}

func archive(header *tar.Header, payload string) []byte {
	var out bytes.Buffer
	writer := tar.NewWriter(&out)
	if err := writer.WriteHeader(header); err != nil {
		panic(err)
	}
	if _, err := writer.Write([]byte(payload)); err != nil {
		panic(err)
	}
	if err := writer.Close(); err != nil {
		panic(err)
	}
	return out.Bytes()
}

func regular(name, payload string, format tar.Format) []byte {
	return archive(&tar.Header{Name: name, Mode: 0644, Size: int64(len(payload)), Format: format}, payload)
}

func checksum(data []byte) {
	for i := 148; i < 156; i++ {
		data[i] = ' '
	}
	total := 0
	for _, value := range data[:512] {
		total += int(value)
	}
	copy(data[148:156], []byte(fmt.Sprintf("%06o\x00 ", total)))
}

func record(key, value string) string {
	body := " " + key + "=" + value + "\n"
	length := len(body) + 1
	for {
		out := fmt.Sprintf("%d%s", length, body)
		if len(out) == length {
			return out
		}
		length = len(out)
	}
}

func pax(body string) []byte {
	data := regular("metadata", body, tar.FormatUSTAR)
	data[156] = tar.TypeXHeader
	checksum(data)
	end := 512 + (len(body)+511)&^511
	return append(append([]byte{}, data[:end]...), regular("file", "", tar.FormatUSTAR)...)
}

func clone(data []byte) []byte { return append([]byte{}, data...) }

func directoryArchive(headers ...*tar.Header) []byte {
	var out bytes.Buffer
	writer := tar.NewWriter(&out)
	for _, header := range headers {
		header.Format = tar.FormatUSTAR
		if err := writer.WriteHeader(header); err != nil {
			panic(err)
		}
		if header.Size != 0 {
			if _, err := writer.Write([]byte("safe")); err != nil {
				panic(err)
			}
		}
	}
	if err := writer.Close(); err != nil {
		panic(err)
	}
	return out.Bytes()
}

func generate(dir string) {
	base := regular("file", "", tar.FormatUSTAR)
	valid := map[string][]byte{
		"base":        base,
		"spaces":      regular("file", "x", tar.FormatUSTAR),
		"binary":      regular("file", "x", tar.FormatGNU),
		"gnu":         archive(&tar.Header{Name: "file", Mode: 0644, Format: tar.FormatGNU, AccessTime: time.Unix(123, 0)}, ""),
		"prefix":      regular(strings.Repeat("p", 120)+"/file", "", tar.FormatUSTAR),
		"pax":         regular(strings.Repeat("a", 300), "", tar.FormatPAX),
		"gnu-long":    regular(strings.Repeat("g", 300), "", tar.FormatGNU),
		"unknown-pax": pax(record("ignored", "binary\x00value")),
	}
	copy(valid["spaces"][124:136], []byte("         1 \x00"))
	checksum(valid["spaces"])
	for i := 124; i < 136; i++ {
		valid["binary"][i] = 0
	}
	valid["binary"][124] = 128
	valid["binary"][135] = 1
	checksum(valid["binary"])
	for _, length := range []int{511, 512, 513} {
		valid[fmt.Sprintf("payload%d", length)] = regular("file", strings.Repeat("x", length), tar.FormatUSTAR)
	}
	for _, format := range []tar.Format{tar.FormatGNU, tar.FormatPAX} {
		valid[fmt.Sprintf("link%d", format)] = archive(&tar.Header{Name: "link", Linkname: strings.Repeat("t", 300), Typeflag: tar.TypeSymlink, Mode: 0777, Format: format}, "")
	}
	// Metadata records are skipped iteratively and do not consume logical entry slots.
	metadata := regular("metadata", "long\x00", tar.FormatGNU)
	metadata[156] = tar.TypeGNULongName
	checksum(metadata)
	valid["chain"] = append(bytes.Repeat(metadata[:1024], 256), base...)
	var names []string
	for name, data := range valid {
		reader := tar.NewReader(bytes.NewReader(data))
		header, err := reader.Next()
		if err != nil {
			panic(name + ": " + err.Error())
		}
		payload, err := io.ReadAll(reader)
		if err != nil {
			panic(err)
		}
		if _, err = reader.Next(); err != io.EOF {
			panic(name + ": expected EOF")
		}
		save(dir, name+".tar", data)
		save(dir, name+".name", []byte(header.Name))
		save(dir, name+".link", []byte(header.Linkname))
		save(dir, name+".data", payload)
		names = append(names, name)
	}
	save(dir, "valid.list", []byte(strings.Join(names, "\n")))
	invalid := map[string][]byte{
		"digits": clone(base), "mode": clone(base), "checksum": clone(base), "overflow": clone(base), "negative": clone(base),
		"partial": clone(base[:511]), "partial-tail": clone(append(clone(base[:512]), 1)),
		"pax-overflow": pax("10 path=x\n9223372036854775807 path=y\n"), "pax-length": pax("1 path=bad\n"), "pax-newline": pax("10 path=x!"),
		"pax-key": pax("5 =x\n"), "pax-nul": pax(record("path", "a\x00b")),
	}
	copy(invalid["digits"][124:136], []byte("0000000000x\x00"))
	checksum(invalid["digits"])
	copy(invalid["mode"][100:108], []byte("000000x\x00"))
	checksum(invalid["mode"])
	invalid["checksum"][154] = 'x'
	for i := 124; i < 136; i++ {
		invalid["overflow"][i] = 0
		invalid["negative"][i] = 255
	}
	invalid["overflow"][124] = 128
	invalid["overflow"][127] = 1
	checksum(invalid["overflow"])
	checksum(invalid["negative"])
	names = nil
	for name, data := range invalid {
		reader := tar.NewReader(bytes.NewReader(data))
		_, err := reader.Next()
		if name == "partial-tail" {
			_, err = reader.Next()
		}
		if err == nil {
			panic(name + ": Go accepted malformed fixture")
		}
		save(dir, name+".tar", data)
		names = append(names, name)
	}
	for _, format := range []tar.Format{tar.FormatGNU, tar.FormatPAX} {
		name := fmt.Sprintf("overlong%d", format)
		save(dir, name+".tar", regular(strings.Repeat("a", 4097), "", format))
		names = append(names, name)
	}
	save(dir, "invalid.list", []byte(strings.Join(names, "\n")))
	// The test overlay lowers the entry cap to three to exercise exact boundaries.
	for _, count := range []int{3, 4} {
		data := append(bytes.Repeat(base[:512], count), make([]byte, 1024)...)
		save(dir, fmt.Sprintf("count%d.tar", count), data)
	}
	for name, path := range map[string]string{"absolute": filepath.Join(dir, "outside", "marker"), "traversal": "../outside/marker"} {
		save(dir, name+".tar", regular(path, "changed", tar.FormatUSTAR))
	}
	unsafeLink := archive(&tar.Header{Name: "link", Linkname: "../outside", Typeflag: tar.TypeSymlink, Mode: 0777, Format: tar.FormatUSTAR}, "")
	save(dir, "unsafe-link.tar", append(clone(unsafeLink[:512]), regular("link/marker", "changed", tar.FormatUSTAR)...))
	file := regular("file", "safe", tar.FormatUSTAR)
	link := archive(&tar.Header{Name: "link", Linkname: "file", Typeflag: tar.TypeSymlink, Mode: 0777, Format: tar.FormatUSTAR}, "")
	save(dir, "extract.tar", append(clone(file[:1024]), link...))
	save(dir, "duplicate.tar", append(clone(base[:512]), base...))
	save(dir, "readonly.tar", directoryArchive(
		&tar.Header{Name: "readonly", Mode: 0500, Typeflag: tar.TypeDir},
		&tar.Header{Name: "readonly/file", Mode: 0644, Size: 4}))
	save(dir, "nested.tar", directoryArchive(
		&tar.Header{Name: "parent/child", Mode: 0500, Typeflag: tar.TypeDir},
		&tar.Header{Name: "parent/child/file", Mode: 0644, Size: 4},
		&tar.Header{Name: "parent", Mode: 0400, Typeflag: tar.TypeDir}))
	save(dir, "late.tar", directoryArchive(
		&tar.Header{Name: "parent/child/file", Mode: 0644, Size: 4},
		&tar.Header{Name: "parent", Mode: 0400, Typeflag: tar.TypeDir},
		&tar.Header{Name: "parent/child", Mode: 0500, Typeflag: tar.TypeDir}))
	save(dir, "alias.tar", directoryArchive(
		&tar.Header{Name: "real/sub", Mode: 0500, Typeflag: tar.TypeDir},
		&tar.Header{Name: "alias", Linkname: "real", Mode: 0777, Typeflag: tar.TypeSymlink},
		&tar.Header{Name: "alias/sub", Mode: 0700, Typeflag: tar.TypeDir}))
	fmt.Printf("Go tar fixtures: %d valid and %d malformed/policy cases\n", len(valid), len(names))
}

func main() {
	if os.Args[1] == "generate" {
		generate(os.Args[2])
		return
	}
	for _, length := range []int{99, 100} {
		data, err := os.ReadFile(filepath.Join(os.Args[2], fmt.Sprintf("writer%d.tar", length)))
		if err != nil {
			panic(err)
		}
		if data[263] != '0' || data[264] != '0' {
			panic("invalid ustar version")
		}
		reader := tar.NewReader(bytes.NewReader(data))
		header, err := reader.Next()
		if err != nil {
			panic(err)
		}
		if header.Name != strings.Repeat("a", length) {
			panic("writer lost name bytes")
		}
		payload, err := io.ReadAll(reader)
		if err != nil || string(payload) != "payload" {
			panic("writer payload")
		}
		if _, err = reader.Next(); err != io.EOF {
			panic("writer trailer")
		}
	}
	fmt.Println("Go tar reader: full-width writer names and trailers passed")
}
