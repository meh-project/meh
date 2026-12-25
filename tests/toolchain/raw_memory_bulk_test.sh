#!/bin/sh
set -eu
compiler=${1:?usage: raw_memory_bulk_test.sh COMPILER STDLIB}
stdlib=${2:?usage: raw_memory_bulk_test.sh COMPILER STDLIB}

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-raw-bulk.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

orig_plugin_dir=${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}
if [ -d "$orig_plugin_dir" ]; then
	export MEH_PLUGIN_DIR="$orig_plugin_dir"
fi
export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

cat >"$tmp/test_bulk.meh" <<'EOF'
@mod main

fn checkBulk() bool
{
	unsafe
	{
		// Allocate via rawRealloc(0, n) and fill with rawMemset
		p = rawRealloc(0, 64)
		if p == 0
		{
			println("FAIL: rawRealloc(0, 64)")
			ret false
		}
		rawMemset(p, 0xAB, 64)
		for i = 0; i < 64; i += 1
		{
			if (rawLoad8(p, i) & 255) != 0xAB
			{
				println("FAIL: rawMemset non-zero")
				ret false
			}
		}
		rawMemset(p, 0, 32)
		for i = 0; i < 32; i += 1
		{
			if (rawLoad8(p, i) & 255) != 0
			{
				println("FAIL: rawMemset zero")
				ret false
			}
		}
		for i = 32; i < 64; i += 1
		{
			if (rawLoad8(p, i) & 255) != 0xAB
			{
				println("FAIL: rawMemset clobbered tail")
				ret false
			}
		}

		// Grow via rawRealloc across slab and large direct boundaries
		for i = 0; i < 64; i += 1
		{
			rawStore8(p, i, (i * 3 + 7) & 255)
		}
		p = rawRealloc(p, 256)
		for i = 0; i < 64; i += 1
		{
			if (rawLoad8(p, i) & 255) != ((i * 3 + 7) & 255)
			{
				println("FAIL: rawRealloc 64->256 data loss")
				ret false
			}
		}
		p = rawRealloc(p, 32768)
		for i = 0; i < 64; i += 1
		{
			if (rawLoad8(p, i) & 255) != ((i * 3 + 7) & 255)
			{
				println("FAIL: rawRealloc 256->32768 data loss")
				ret false
			}
		}
		p = rawRealloc(p, 48)
		for i = 0; i < 48; i += 1
		{
			if (rawLoad8(p, i) & 255) != ((i * 3 + 7) & 255)
			{
				println("FAIL: rawRealloc shrink data loss")
				ret false
			}
		}

		// rawMemcpy + rawMemcmp
		q = rawAlloc(48)
		rawMemcpy(q, p, 48)
		if rawMemcmp(p, q, 48) != 0
		{
			println("FAIL: rawMemcmp equal")
			ret false
		}
		rawStore8(q, 37, 255)
		rawStore8(p, 37, 10)
		if rawMemcmp(p, q, 48) >= 0
		{
			println("FAIL: rawMemcmp unsigned <")
			ret false
		}
		if rawMemcmp(q, p, 48) <= 0
		{
			println("FAIL: rawMemcmp unsigned >")
			ret false
		}

		// rawCopyFromBytes & rawCopyToBytes
		src = strbytes("hello bulk memory intrinsics!")
		n = len(src)
		buf = rawAlloc(uint64(n))
		rawCopyFromBytes(buf, src, n)
		dst = bytes(n)
		rawCopyToBytes(buf, dst, n)
		if str(dst) != "hello bulk memory intrinsics!"
		{
			println("FAIL: rawCopy roundtrip got " + str(dst))
			ret false
		}

		rawFree(buf)
		rawFree(q)
		p = rawRealloc(p, 0)
		if p != 0
		{
			println("FAIL: rawRealloc(p, 0)")
			ret false
		}
	}
	ret true
}

fn main()
{
	if !checkBulk()
	{
		exit(1)
	}
	println("OK")
}
EOF

# Reject writing into borrowed []byte slice
cat >"$tmp/bad_borrow.meh" <<'EOF'
@mod main

fn badWrite(b:borrow []byte)
{
	unsafe
	{
		p = rawAlloc(8)
		rawCopyToBytes(p, b, 4)
		rawFree(p)
	}
}

fn main()
{
	buf = bytes(8)
	badWrite(buf)
}
EOF

if "$compiler" build "$tmp/bad_borrow.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bad_borrow" >"$tmp/bad.out" 2>&1; then
	echo "FAIL: expected rawCopyToBytes on borrowed []byte to fail" >&2
	exit 1
fi

# ARM64 ARC mode
"$compiler" build "$tmp/test_bulk.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bulk_arm64_arc"
out=$("$tmp/bulk_arm64_arc")
if [ "$out" != "OK" ]; then
	echo "FAIL: arm64 arc output: $out" >&2
	exit 1
fi

# ARM64 Arena mode
"$compiler" build "$tmp/test_bulk.meh" --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bulk_arm64_arena"
out=$("$tmp/bulk_arm64_arena")
if [ "$out" != "OK" ]; then
	echo "FAIL: arm64 arena output: $out" >&2
	exit 1
fi

# AMD64 ARC + Arena cross-compile + Rosetta execution if available
"$compiler" build "$tmp/test_bulk.meh" -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bulk_amd64_arc"
"$compiler" build "$tmp/test_bulk.meh" -T darwin/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bulk_amd64_arena"
"$compiler" build "$tmp/test_bulk.meh" -T windows/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bulk_win_amd64.exe"

if arch -x86_64 "$tmp/bulk_amd64_arc" >"$tmp/amd64_arc.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64_arc.out")
	if [ "$out" != "OK" ]; then
		echo "FAIL: darwin/x86_64 arc output: $out" >&2
		exit 1
	fi
fi

if arch -x86_64 "$tmp/bulk_amd64_arena" >"$tmp/amd64_arena.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64_arena.out")
	if [ "$out" != "OK" ]; then
		echo "FAIL: darwin/x86_64 arena output: $out" >&2
		exit 1
	fi
fi

echo "PASS: raw_memory_bulk_test.sh"
