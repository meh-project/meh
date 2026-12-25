#!/bin/sh
set -eu
compiler=${1:?usage: slice_make_test.sh COMPILER STDLIB}
stdlib=${2:?usage: slice_make_test.sh COMPILER STDLIB}

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-slice-make.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

orig_plugin_dir=${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}
if [ -d "$orig_plugin_dir" ]; then
	export MEH_PLUGIN_DIR="$orig_plugin_dir"
fi
export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

cat >"$tmp/test_make.meh" <<'EOF'
@mod main

class Node
{
	id:int64
	fn init(id:int64)
	{
		self.id = id
	}
}

struct Pair
{
	a:int64
	b:int64
}

// Ensure user-defined make() still works alongside make([]T, ...)
fn make(x:int64) int64
{
	ret x + 1
}

fn checkSlices() bool
{
	if make(41) != 42
	{
		println("FAIL: user make()")
		ret false
	}

	// make([]int64, len) and make([]int64, len, cap)
	a = make([]int64, 5)
	if (len(a) != 5) or (cap(a) != 5)
	{
		println("FAIL: make([]int64, 5)")
		ret false
	}
	for i = 0; i < 5; i += 1
	{
		if a[i] != 0
		{
			println("FAIL: zero init int64")
			ret false
		}
		a[i] = i * 10
	}

	b = make([]int64, 0, 128)
	if (len(b) != 0) or (cap(b) != 128)
	{
		println("FAIL: make([]int64, 0, 128)")
		ret false
	}
	for i = 0; i < 128; i += 1
	{
		append(b, i)
	}
	if (len(b) != 128) or (cap(b) != 128) or (b[127] != 127)
	{
		println("FAIL: append within pre-allocated cap")
		ret false
	}
	clear(b)
	if (len(b) != 0) or (cap(b) != 128)
	{
		println("FAIL: clear preserved cap")
		ret false
	}
	append(b, 99)
	if (len(b) != 1) or (b[0] != 99) or (cap(b) != 128)
	{
		println("FAIL: reuse after clear")
		ret false
	}

	// new([]int64, len, cap) alias
	c = new([]int64, 3, 16)
	if (len(c) != 3) or (cap(c) != 16) or (c[2] != 0)
	{
		println("FAIL: new([]int64, 3, 16)")
		ret false
	}

	// []byte pre-allocation
	bs = make([]byte, 4, 64)
	if (len(bs) != 4) or (cap(bs) != 64)
	{
		println("FAIL: make([]byte, 4, 64)")
		ret false
	}
	if (bs[0] != 0) or (bs[3] != 0)
	{
		println("FAIL: byte zero init")
		ret false
	}
	bs[0] = 65
	append(bs, 66)
	if (len(bs) != 5) or (cap(bs) != 64) or (bs[0] != 65) or (bs[4] != 66)
	{
		println("FAIL: byte append in cap")
		ret false
	}

	// []error pre-allocation must zero-init slots to nil (not empty string)
	errs = make([]error, 4, 8)
	if (len(errs) != 4) or (cap(errs) != 8) or (errs[0] != nil) or (errs[3] != nil)
	{
		println("FAIL: make([]error, 4, 8) nil init")
		ret false
	}
	errs[1] = error("boom")
	if (errs[0] != nil) or (errs[1] == nil) or (errs[1].str() != "boom")
	{
		println("FAIL: make([]error) assign")
		ret false
	}
	truncate(bs, 1)
	if (len(bs) != 1) or (cap(bs) != 64) or (bs[0] != 65)
	{
		println("FAIL: byte truncate")
		ret false
	}

	// []string pre-allocation (elements must be valid empty strings)
	ss = make([]string, 3, 10)
	if (len(ss) != 3) or (cap(ss) != 10)
	{
		println("FAIL: make([]string, 3, 10)")
		ret false
	}
	if (len(ss[0]) != 0) or (ss[1] != "") or ((ss[2] + "x") != "x")
	{
		println("FAIL: string zero init")
		ret false
	}
	ss[1] = "hello" + " world"
	if ss[1] != "hello world"
	{
		println("FAIL: string assign")
		ret false
	}

	// []Class pre-allocation
	ns = make([]Node, 2, 8)
	if (len(ns) != 2) or (cap(ns) != 8) or (ns[0] != nil) or (ns[1] != nil)
	{
		println("FAIL: make([]Node, 2, 8)")
		ret false
	}
	ns[0] = new Node(7)
	append(ns, new Node(9))
	if (len(ns) != 3) or (cap(ns) != 8) or (ns[0].id != 7) or (ns[2].id != 9)
	{
		println("FAIL: class slice ops")
		ret false
	}

	// []ValueStruct with zero initial length and pre-allocated capacity
	ps = make([]Pair, 0, 16)
	if (len(ps) != 0) or (cap(ps) != 16)
	{
		println("FAIL: make([]Pair, 0, 16)")
		ret false
	}
	append(ps, new Pair{a: 1, b: 2})
	if (len(ps) != 1) or (cap(ps) != 16) or (ps[0].b != 2)
	{
		println("FAIL: struct slice append")
		ret false
	}

	ret true
}

fn main()
{
	if !checkSlices()
	{
		exit(1)
	}
	println("OK")
}
EOF

# Trap check: len > cap must abort
cat >"$tmp/trap_bounds.meh" <<'EOF'
@mod main
fn main()
{
	_ = make([]int64, 10, 5)
}
EOF

# Reject non-zero length for value struct slice
cat >"$tmp/bad_struct_len.meh" <<'EOF'
@mod main
struct Pair { a:int64 }
fn main()
{
	_ = make([]Pair, 4)
}
EOF

if "$compiler" build "$tmp/bad_struct_len.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/bad_struct_len" >"$tmp/bad.out" 2>&1; then
	echo "FAIL: expected non-zero make([]ValueStruct, 4) to fail" >&2
	exit 1
fi

# ARM64 ARC (with MEH_LEAK=1) + Arena
"$compiler" build "$tmp/test_make.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/make_arm64_arc"
out=$(MEH_LEAK=1 "$tmp/make_arm64_arc")
if [ "$out" != "OK" ]; then
	echo "FAIL: arm64 arc output: $out" >&2
	exit 1
fi

"$compiler" build "$tmp/test_make.meh" --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/make_arm64_arena"
out=$("$tmp/make_arm64_arena")
if [ "$out" != "OK" ]; then
	echo "FAIL: arm64 arena output: $out" >&2
	exit 1
fi

# Bounds trap verification
"$compiler" build "$tmp/trap_bounds.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/trap_bounds"
if "$tmp/trap_bounds" >"$tmp/trap.out" 2>&1; then
	echo "FAIL: expected len > cap to trap" >&2
	exit 1
fi

# AMD64 cross-compile + Rosetta execution if available
"$compiler" build "$tmp/test_make.meh" -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/make_amd64_arc"
"$compiler" build "$tmp/test_make.meh" -T windows/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/make_win_amd64.exe"
if arch -x86_64 "$tmp/make_amd64_arc" >"$tmp/amd64.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64.out")
	if [ "$out" != "OK" ]; then
		echo "FAIL: darwin/x86_64 output: $out" >&2
		exit 1
	fi
fi

echo "PASS: slice_make_test.sh"
