#!/bin/sh
set -eu
compiler=${1:?usage: memory_arena_test.sh COMPILER STDLIB}
stdlib=${2:?standard library required}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
case "$stdlib" in /*) ;; *) stdlib=$PWD/$stdlib ;; esac
repo_root=$(cd "$(dirname "$0")/../.." && pwd)
runtime_dir=$repo_root/runtime

work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-memory-arena.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then
		rm -rf "$work"
	else
		printf 'Memory arena test artefacts: %s\n' "$work" >&2
	fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export MEH_CACHE_DIR=$work/cache
unset MEH_BACKEND
unset MEH_TMPDIR

cd "$work"
cat >arena_app.meh <<'MEH'
@inc strings

class Node
{
	name:string
	value:int64
	next:Node

	fn init(name:string, value:int64)
	{
		self.name = name
		self.value = value
	}
}

struct Pair
{
	label:string
	count:int64
}

mut deferCount:int64 = 0

fn bumpDefer()
{
	deferCount += 1
}

fn exerciseDefer() int64
{
	defer bumpDefer()
	ret 7
}

fn arenaWorker(worker:int64, ch:chan[int64])
{
	local = new([]string)
	for j = 0; j < 200; j += 1
	{
		append(local, "w" + worker.str() + "-" + j.str())
	}
	ch <- len(local)
}

fn main() int64
{
	// 1. String aliasing safety: b = a; a += "!" must not mutate b.
	a = "hello"
	a += " "
	b = a
	a += "world"
	if b != "hello " or a != "hello world"
	{
		ret 1
	}

	// 2. Class graph allocation (triggers multiple bump allocations).
	head:Node
	for i = 0; i < 2000; i += 1
	{
		n = new Node("n-" + i.str(), i)
		n.next = head
		head = n
	}
	sum:int64 = 0
	for cur = head; cur != nil; cur = cur.next
	{
		sum += cur.value
	}
	if sum != 1999000
	{
		ret 2
	}

	// 3. Value-type struct copy semantics preserved.
	p1:Pair
	p1.label = "orig"
	p1.count = 10
	p2 = p1
	p2.count = 99
	p2.label = "copy"
	if p1.count != 10 or p1.label != "orig" or p2.count != 99 or p2.label != "copy"
	{
		ret 3
	}

	// 4. Lists, maps, sets, bytes, large allocation (> 2 MiB).
	items = new([]string)
	m = new(map[string]int64)
	for i = 0; i < 256; i += 1
	{
		k = "k" + i.str()
		append(items, k)
		m[k] = i * 3
	}
	if len(items) != 256 or m["k255"] != 765
	{
		ret 4
	}
	big = strings.Repeat("x", 3 * 1024 * 1024)
	if len(big) != 3 * 1024 * 1024
	{
		ret 5
	}

	// 5. defer still runs normally.
	if exerciseDefer() != 7 or deferCount != 1
	{
		ret 6
	}

	// 6. Coroutines and channels work with multi-threaded arena allocation.
	ch = new(chan[int64], 4)
	for w = 0; w < 4; w += 1
	{
		co arenaWorker(w, ch)
	}
	total:int64 = 0
	for w = 0; w < 4; w += 1
	{
		total += <-ch
	}
	if total != 800
	{
		ret 7
	}

	ret 0
}
MEH

# 1. Static runtime + static stdlib arena build and run.
"$compiler" build --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o arena_static arena_app.meh
./arena_static

# 2. Default (shared provider) arena build and run.
"$compiler" build --memory=arena --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o arena_shared arena_app.meh
./arena_shared

# 3. Default ARC build still works cleanly with the same cache dir.
"$compiler" build --memory=arc --static-runtime --static-stdlib --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o arc_static arena_app.meh
./arc_static

# 4. Reject invalid combinations.
if "$compiler" run --memory=arena --leakcheck --stdlib "$stdlib" --runtime-dir "$runtime_dir" arena_app.meh >/dev/null 2>&1; then
	printf 'FAIL: --memory=arena --leakcheck unexpectedly succeeded\n' >&2
	exit 1
fi
if "$compiler" build --memory=arena --runtime=full --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o bad_full arena_app.meh >/dev/null 2>&1; then
	printf 'FAIL: --memory=arena --runtime=full unexpectedly succeeded\n' >&2
	exit 1
fi

# 5. Single-threaded inline ARC + borrowed-alias + move() safety.
cat >arc_inline.meh <<'MEH'
@mod main

class Counter
{
	n:int64
}

class Box
{
	v:int64
	s:string
	c:Counter

	fn deinit()
	{
		if self.c != nil
		{
			self.c.n += 1
		}
	}
}

interface Greeter
{
	fn greet() string
}

class Hello
{
	prefix:string

	fn greet() string
	{
		ret self.prefix + "!"
	}
}

fn consume(x:take Box) int64
{
	ret x.v
}

fn churn(b:Box, s:string) int64
{
	a = b
	c = a
	t = s
	u = t
	lit = "immortal"
	ret a.v + c.v + len(u) + len(lit)
}

fn testMove(b:Box) int64
{
	a = b
	ret consume(move(a))
}

fn main() int64
{
	empty:Box = nil
	if empty != nil
	{
		ret 1
	}
	ctr = new Counter
	lit = "immortal"
	heap = lit + "-heap"
	total:int64 = 0
	for i:int64 = 0; i < 50; i += 1
	{
		b = new Box
		b.v = i
		b.s = heap
		b.c = ctr
		total += churn(b, lit)
		total += churn(b, heap)
		total += testMove(b)
	}
	h = new Hello
	h.prefix = "hi"
	g:Greeter = h
	g2 = g
	if g2.greet() != "hi!"
	{
		ret 2
	}
	if ctr.n != 50
	{
		ret 3
	}
	if total != 7975
	{
		ret 4
	}
	ret 0
}
MEH

"$compiler" build --memory=arc --static-runtime --static-stdlib --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o arc_inline arc_inline.meh
./arc_inline

# 6. Cross-build AMD64 coverage on Darwin hosts (plus Rosetta execution if available).
if [ "$(uname -s)" = "Darwin" ]; then
	"$compiler" build --target darwin/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o arena_amd64 arena_app.meh
	"$compiler" build --target darwin/x86_64 --memory=arc --static-runtime --static-stdlib --stdlib "$stdlib" --runtime-dir "$runtime_dir" -o arc_inline_amd64 arc_inline.meh
	if arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
		./arena_amd64
		./arc_inline_amd64
	fi
fi

printf 'PASS: memory_arena_test.sh\n'
