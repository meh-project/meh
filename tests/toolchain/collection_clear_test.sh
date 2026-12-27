#!/bin/sh
set -eu
compiler=${1:?usage: collection_clear_test.sh COMPILER STDLIB}
stdlib=${2:?usage: collection_clear_test.sh COMPILER STDLIB}

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-collection-clear.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/clear_test.meh" <<'EOF'
@mod main

class Counter
{
	n:int64
}

class Tracked
{
	id:int64
	counter:Counter
	fn init(id:int64, counter:Counter)
	{
		self.id = id
		self.counter = counter
	}
	fn deinit()
	{
		self.counter.n += 1
	}
}

fn main()
{
	counter = new Counter
	// 1. Plain []int: clear, truncate, cap preservation, no-op on n >= len
	nums = new([]int64)
	for i = 0; i < 10; i += 1
	{
		append(nums, i * 10)
	}
	origCap = cap(nums)
	if origCap < 10
	{
		println("FAIL: initial cap")
		exit(1)
	}
	truncate(nums, 20)
	if (len(nums) != 10) or (cap(nums) != origCap)
	{
		println("FAIL: truncate noop")
		exit(1)
	}
	hugeCount:uint64 = uint64(1) << 63
	truncate(nums, hugeCount)
	if (len(nums) != 10) or (cap(nums) != origCap)
	{
		println("FAIL: truncate uint64 high bit")
		exit(1)
	}
	maxU64:uint64 = uint64(0xFFFFFFFFFFFFFFFF)
	nums.truncate(maxU64)
	if (len(nums) != 10) or (cap(nums) != origCap)
	{
		println("FAIL: method truncate uint64 max")
		exit(1)
	}
	truncate(nums, 4)
	if (len(nums) != 4) or (cap(nums) != origCap) or (nums[3] != 30)
	{
		println("FAIL: truncate 4")
		exit(1)
	}
	nums.truncate(2)
	if (len(nums) != 2) or (cap(nums) != origCap) or (nums[1] != 10)
	{
		println("FAIL: method truncate 2")
		exit(1)
	}
	clear(nums)
	if (len(nums) != 0) or (cap(nums) != origCap)
	{
		println("FAIL: clear nums")
		exit(1)
	}
	append(nums, 99)
	if (len(nums) != 1) or (nums[0] != 99) or (cap(nums) != origCap)
	{
		println("FAIL: reuse after clear")
		exit(1)
	}
	nums.clear()
	if (len(nums) != 0) or (cap(nums) != origCap)
	{
		println("FAIL: method clear nums")
		exit(1)
	}

	// 2. []byte
	bs = new([]byte)
	for i = 0; i < 16; i += 1
	{
		append(bs, byte(i + 65))
	}
	bCap = cap(bs)
	bs.truncate(5)
	if (len(bs) != 5) or (cap(bs) != bCap) or (bs[4] != 69)
	{
		println("FAIL: bytes truncate")
		exit(1)
	}
	clear(bs)
	if (len(bs) != 0) or (cap(bs) != bCap)
	{
		println("FAIL: bytes clear")
		exit(1)
	}
	// 2b. bytesView + clear + append must detach instead of mutating parent
	parent = strbytes("hello")
	view = parent[0:5]
	clear(view)
	append(view, byte('X'))
	if (parent[0] != byte('h')) or (len(view) != 1) or (view[0] != byte('X'))
	{
		println("FAIL: bytesView clear+append mutated parent")
		exit(1)
	}

	// 3. []string
	strs = new([]string)
	for i = 0; i < 8; i += 1
	{
		append(strs, "item-" + i.str())
	}
	sCap = cap(strs)
	truncate(strs, 3)
	if (len(strs) != 3) or (cap(strs) != sCap) or (strs[2] != "item-2")
	{
		println("FAIL: strings truncate")
		exit(1)
	}
	clear(strs)
	if (len(strs) != 0) or (cap(strs) != sCap)
	{
		println("FAIL: strings clear")
		exit(1)
	}

	// 4. []Tracked (ARC class elements with deinit)
	objs = new([]Tracked)
	for i = 0; i < 6; i += 1
	{
		append(objs, new Tracked(i, counter))
	}
	oCap = cap(objs)
	if counter.n != 0
	{
		println("FAIL: premature deinit")
		exit(1)
	}
	truncate(objs, 2)
	if (len(objs) != 2) or (cap(objs) != oCap) or (counter.n != 4)
	{
		println("FAIL: tracked truncate deinit=" + counter.n.str())
		exit(1)
	}
	clear(objs)
	if (len(objs) != 0) or (cap(objs) != oCap) or (counter.n != 6)
	{
		println("FAIL: tracked clear deinit=" + counter.n.str())
		exit(1)
	}

	// 5. map[string]int and map[string]Tracked
	m = new(map[string]int64)
	m["a"] = 1
	m["b"] = 2
	m["c"] = 3
	clear(m)
	if len(m) != 0
	{
		println("FAIL: map clear len")
		exit(1)
	}
	_, foundA = m["a"]
	if foundA
	{
		println("FAIL: map clear still contains a")
		exit(1)
	}
	m["d"] = 42
	if (len(m) != 1) or (m["d"] != 42)
	{
		println("FAIL: map reuse")
		exit(1)
	}
	m.clear()
	if len(m) != 0
	{
		println("FAIL: map method clear")
		exit(1)
	}

	mo = new(map[string]Tracked)
	mo["x"] = new Tracked(10, counter)
	mo["y"] = new Tracked(20, counter)
	mo.clear()
	if (len(mo) != 0) or (counter.n != 8)
	{
		println("FAIL: map tracked clear deinit=" + counter.n.str())
		exit(1)
	}

	// 6. set[int] and set[string]
	si = new(set[int64])
	si.add(1)
	si.add(2)
	si.add(3)
	clear(si)
	if (len(si) != 0) or si.contains(2)
	{
		println("FAIL: set int clear")
		exit(1)
	}
	si.add(7)
	if (len(si) != 1) or !si.contains(7)
	{
		println("FAIL: set int reuse")
		exit(1)
	}

	ss = new(set[string])
	ss.add("alpha")
	ss.add("beta")
	ss.clear()
	if (len(ss) != 0) or ss.contains("alpha")
	{
		println("FAIL: set string clear")
		exit(1)
	}
	ss.add("gamma")
	if (len(ss) != 1) or !ss.contains("gamma")
	{
		println("FAIL: set string reuse")
		exit(1)
	}

	println("OK")
}
EOF

cat >"$tmp/neg_trap.meh" <<'EOF'
@mod main
fn main()
{
	xs = [1, 2, 3]
	truncate(xs, -1)
}
EOF

export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

# 1. Native ARM64 execution
"$compiler" build "$tmp/clear_test.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/clear_arm64"
out=$("$tmp/clear_arm64")
if [ "$out" != "OK" ]; then
	echo "FAIL: unexpected output: $out" >&2
	exit 1
fi

# 2. Negative truncate traps
"$compiler" build "$tmp/neg_trap.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/neg_trap"
if "$tmp/neg_trap" >/dev/null 2>&1; then
	echo "FAIL: negative truncate should have trapped" >&2
	exit 1
fi

# 3. AMD64 cross-compile
"$compiler" build "$tmp/clear_test.meh" -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/clear_amd64"

# 4. Borrowed / read-only mutation rejection
cat >"$tmp/ro_reject.meh" <<'EOF'
@mod main
fn bad(xs:ro []int)
{
	clear(xs)
}
fn main()
{
	xs = [1, 2, 3]
	bad(xs)
}
EOF
if "$compiler" check "$tmp/ro_reject.meh" --stdlib "$stdlib" >/dev/null 2>&1; then
	echo "FAIL: clear() on ro list should have failed check" >&2
	exit 1
fi

echo "PASS: collection_clear_test.sh"
