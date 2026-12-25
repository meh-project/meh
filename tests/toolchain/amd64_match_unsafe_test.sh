#!/bin/sh
set -eu
compiler=${1:?usage: amd64_match_unsafe_test.sh COMPILER STDLIB}
stdlib=${2:?usage: amd64_match_unsafe_test.sh COMPILER STDLIB}

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-match-unsafe.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

orig_plugin_dir=${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}
if [ -d "$orig_plugin_dir" ]; then
	export MEH_PLUGIN_DIR="$orig_plugin_dir"
fi
export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

cat >"$tmp/test_amd64.meh" <<'EOF'
@mod main

class Box
{
	tag:string
	val:int64
	fn init(tag:string, val:int64)
	{
		self.tag = tag
		self.val = val
	}
}

fn isSpecial(name:string) bool
{
	ret match name
	{
		"__LINE__" | "__FILE__": true
		?: false
	}
}

fn classifyCode(n:int64) string
{
	label = match n
	{
		0: "zero"
		1, 2: "small"
		?: match n
		{
			42: "answer"
			?: "other"
		}
	}
	ret label
}

fn checkShortCircuit(flag:bool, name:string) bool
{
	ret flag and match name
	{
		"ok": true
		?: false
	}
}

fn worker() {}

fn runUnsafeWithARC(bs:[]byte, name:string) int64
{
	m = new(map[string]Box)
	m["a"] = new Box("first", 10)
	bonus = match name
	{
		"__LINE__" | "__FILE__": 100
		?: 1
	}
	label = match name
	{
		"__LINE__": "line"
		?: "other"
	}
	p:uint64 = 0
	unsafe
	{
		p = rawAlloc(uint64(len(bs) + 8))
		rawStore8(p, 0, rawLoad8(rawLoadPtr(rawAddr(bs), 24), 0))
		rawStore8(rawLoadPtr(rawAddr(bs), 24), 0, 90)
		v = rawLoad8(p, 0)
		rawFree(p)
		if (v == 104) and (label == "line")
		{
			ret bonus + m["a"].val
		}
	}
	ret 0
}

fn main()
{
	h = co worker()
	wait(h)
	if !isSpecial("__LINE__") or !isSpecial("__FILE__") or isSpecial("other")
	{
		println("FAIL: isSpecial")
		exit(1)
	}
	if (classifyCode(0) != "zero") or (classifyCode(2) != "small") or (classifyCode(42) != "answer") or (classifyCode(9) != "other")
	{
		println("FAIL: classifyCode")
		exit(1)
	}
	if checkShortCircuit(false, "ok") or !checkShortCircuit(true, "ok") or checkShortCircuit(true, "no")
	{
		println("FAIL: checkShortCircuit")
		exit(1)
	}
	buf = strbytes("hi")
	got = runUnsafeWithARC(buf, "__LINE__")
	if (got != 110) or (buf[0] != 90)
	{
		println("FAIL: runUnsafeWithARC=" + got.str())
		exit(1)
	}
	println("OK")
}
EOF

# Verify native ARM64 execution first
"$compiler" build "$tmp/test_amd64.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/test_arm64"
out=$("$tmp/test_arm64")
if [ "$out" != "OK" ]; then
	echo "FAIL: arm64 output: $out" >&2
	exit 1
fi

# Verify AMD64 cross-compiles (darwin/x86_64 and windows/x86_64)
"$compiler" build "$tmp/test_amd64.meh" -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/test_darwin_amd64"
"$compiler" build "$tmp/test_amd64.meh" -T windows/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/test_windows_amd64.exe"

# Run on Rosetta 2 if available
if arch -x86_64 "$tmp/test_darwin_amd64" >"$tmp/amd64.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64.out")
	if [ "$out" != "OK" ]; then
		echo "FAIL: darwin/x86_64 execution output: $out" >&2
		exit 1
	fi
fi

echo "PASS: amd64_match_unsafe_test.sh"
