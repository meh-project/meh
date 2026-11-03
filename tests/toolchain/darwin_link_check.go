package main

import (
	"bytes"
	"debug/macho"
	"encoding/json"
	"fmt"
	"os"
	"strconv"
	"strings"
)

func fail(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "Darwin direct link: "+format+"\n", args...)
	os.Exit(1)
}

func packed(value string) uint32 {
	parts := strings.Split(value, ".")
	var result uint32
	for i, part := range parts {
		n, err := strconv.ParseUint(part, 10, 16)
		if err != nil || i > 2 {
			fail("invalid test version %q", value)
		}
		result |= uint32(n) << uint(16-i*8)
	}
	return result
}

func main() {
	if len(os.Args) == 4 && os.Args[1] == "sdk-version" {
		path, version := os.Args[2], os.Args[3]
		data, err := os.ReadFile(path)
		if err != nil {
			fail("read test SDK: %v", err)
		}
		var settings map[string]json.RawMessage
		if err := json.Unmarshal(data, &settings); err != nil {
			fail("parse test SDK: %v", err)
		}
		settings["Version"], _ = json.Marshal(version)
		data, err = json.Marshal(settings)
		if err != nil {
			fail("encode test SDK: %v", err)
		}
		if err := os.WriteFile(path, data, 0600); err != nil {
			fail("update test SDK: %v", err)
		}
		return
	}
	if len(os.Args) != 7 {
		fail("usage: CHECK IMAGE ARGV SDKROOT MINIMUM SDKVERSION KIND")
	}
	image, argvPath, sdkRoot := os.Args[1], os.Args[2], os.Args[3]
	minimum, sdk, kind := os.Args[4], os.Args[5], os.Args[6]
	data, err := os.ReadFile(argvPath)
	if err != nil {
		fail("read selected linker arguments: %v", err)
	}
	args := strings.Split(strings.TrimSuffix(string(data), "\x00"), "\x00")
	for i, arg := range args {
		if arg == "-needed_library" && i+1 < len(args) && strings.HasSuffix(args[i+1], ".a") {
			fail("static archive passed as a required dylib: %q", args[i+1])
		}
	}
	joined := "\x00" + strings.Join(args, "\x00") + "\x00"
	selectedSDK := sdkRoot
	for i, arg := range args {
		if arg != "-syslibroot" || i+1 >= len(args) {
			continue
		}
		selectedSDK = args[i+1]
		if selectedSDK == sdkRoot {
			continue
		}
		if !strings.HasSuffix(selectedSDK, "/search"+sdkRoot) {
			fail("SDK snapshot does not preserve the selected root: %q", selectedSDK)
		}
		if _, err := os.Lstat(selectedSDK); !os.IsNotExist(err) {
			fail("SDK snapshot was not cleaned: %q (%v)", selectedSDK, err)
		}
	}
	for _, sequence := range [][]string{
		{"-arch", "arm64", "-platform_version", "macos", minimum, sdk, "-syslibroot", selectedSDK},
		{"-rpath", "@loader_path/forwarded", "-rpath", "@loader_path/separate", "-rpath", "@loader_path/direct space", "-framework", "Foundation"},
	} {
		if !strings.Contains(joined, "\x00"+strings.Join(sequence, "\x00")+"\x00") {
			fail("missing ordered argument sequence %q in %q", sequence, args)
		}
	}
	f, err := macho.Open(image)
	if err != nil {
		fail("open linked image: %v", err)
	}
	defer f.Close()
	expectedType := macho.TypeExec
	if kind == "dylib" {
		expectedType = macho.TypeDylib
	}
	if f.Type != expectedType || f.Cpu != macho.CpuArm64 {
		fail("wrong output type/CPU: %v/%v", f.Type, f.Cpu)
	}
	buildVersion, installName := false, ""
	rpaths := make(map[string]bool)
	for _, load := range f.Loads {
		raw := load.Raw()
		if len(raw) < 8 {
			continue
		}
		switch f.ByteOrder.Uint32(raw) {
		case 0x32:
			if len(raw) < 24 || f.ByteOrder.Uint32(raw[8:]) != 1 || f.ByteOrder.Uint32(raw[12:]) != packed(minimum) || f.ByteOrder.Uint32(raw[16:]) != packed(sdk) {
				fail("incorrect macOS build-version command")
			}
			buildVersion = true
		case 0xd:
			if len(raw) < 24 {
				fail("short dylib identity command")
			}
			at := f.ByteOrder.Uint32(raw[8:])
			if int(at) >= len(raw) {
				fail("invalid dylib identity offset")
			}
			installName = string(bytes.TrimRight(raw[at:], "\x00"))
		}
		if path, ok := load.(*macho.Rpath); ok {
			rpaths[path.Path] = true
		}
	}
	if !buildVersion {
		fail("missing build-version command")
	}
	for _, path := range []string{"@loader_path/forwarded", "@loader_path/separate", "@loader_path/direct space"} {
		if !rpaths[path] {
			fail("missing linked rpath %q", path)
		}
	}
	if kind == "dylib" && installName != "@rpath/libprobe.dylib" {
		fail("incorrect dylib install name %q", installName)
	}
}
