#!/bin/sh
set -eu
compiler=${1:?usage: arena_scope_test.sh COMPILER STDLIB}
stdlib=${2:?usage: arena_scope_test.sh COMPILER STDLIB}

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-arena-scope.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

orig_plugin_dir=${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}
if [ -d "$orig_plugin_dir" ]; then
	export MEH_PLUGIN_DIR="$orig_plugin_dir"
fi
export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

cat >"$tmp/test_arena.meh" <<'EOF'
@mod main
@inc asm/arm64
@inc mem
@inc os

mut persistentMsg:string = ""

fn runPhase(seed:int64) int64
{
	arena = mem.NewArena()
	prev = mem.SwitchArena(arena)
	defer arena.Destroy()
	defer mem.SwitchArena(prev)

	// Allocate > 12 MiB of small chunks + a 4 MiB large direct block
	total:int64 = 0
	for i = 0; i < 64; i += 1
	{
		chunk = make([]byte, 262144)
		chunk[0] = byte((seed + i) & 255)
		total += int64(chunk[0])
	}
	big = make([]byte, 4194304)
	big[100] = byte(seed & 255)
	total += int64(big[100])
	ret total
}

fn testIndependentArenas(active:bool)
{
	// 1. Phase ping-pong: feArena -> irArena -> feArena.Destroy() -> optArena -> irArena.Destroy()
	baseBytes = mem.BytesUsed()
	feArena = mem.NewArena()
	prev0 = mem.SwitchArena(feArena)
	if active and (prev0 != nil)
	{
		println("FAIL: expected nil prev from global arena")
		exit(1)
	}
	feData = make([]byte, 6291456)
	feData[0] = 17
	feData[6291455] = 31
	for i = 0; i < 16; i += 1
	{
		c = make([]byte, 524288)
		c[0] = byte(i + 1)
	}
	feBytes = feArena.BytesUsed()
	if active and (feBytes < 12582912)
	{
		println("FAIL: feArena bytes too small: " + feBytes.str())
		exit(1)
	}

	// Switch to irArena while feArena is still live and readable
	irArena = mem.NewArena()
	prev1 = mem.SwitchArena(irArena)
	if active and (prev1 != feArena)
	{
		println("FAIL: SwitchArena did not return feArena")
		exit(1)
	}
	irData = make([]byte, 1048576)
	irData[0] = feData[0] + 1
	irData[1048575] = feData[6291455] + 1
	for i = 0; i < 8; i += 1
	{
		c = make([]byte, 524288)
		c[0] = byte(i + 10)
	}
	// Persistent allocation while inside irArena must survive irArena.Destroy()
	mem.EnterPersistent()
	keptStr = "survived-" + "irArena-" + "destroy"
	mem.ExitPersistent()

	// Destroy feArena while irArena is active
	feArena.Destroy()
	feArena.Destroy() // double-destroy must be a safe no-op
	if active and (feArena.BytesUsed() != 0)
	{
		println("FAIL: feArena still owns bytes after Destroy: " + feArena.BytesUsed().str())
		exit(1)
	}
	// irData must remain intact after feArena.Destroy()
	if (irData[0] != 18) or (irData[1048575] != 32)
	{
		println("FAIL: irData corrupted by feArena.Destroy")
		exit(1)
	}

	// Per-arena Mark/Rewind keeps slabs warm without unmapping
	irBeforeRewind = irArena.BytesUsed()
	m = irArena.Mark()
	for i = 0; i < 16; i += 1
	{
		s = make([]byte, 524288)
		s[0] = byte(i)
	}
	irPeak = irArena.BytesUsed()
	irArena.Rewind(m)
	irAfterRewind = irArena.BytesUsed()
	if active and (irAfterRewind < irPeak)
	{
		println("FAIL: irArena.Rewind unmapped warm chunks: peak=" + irPeak.str() + " after=" + irAfterRewind.str())
		exit(1)
	}
	if active and (irPeak <= irBeforeRewind)
	{
		println("FAIL: irArena did not grow before Rewind")
		exit(1)
	}
	// Global mem.Mark / mem.Rewind operates on the active arena
	gm = mem.Mark()
	_ = make([]byte, 262144)
	mem.Rewind(gm)

	// Reset drops extra chunks down to <= 1 warm 4 MiB chunk
	irArena.Reset()
	irAfterReset = irArena.BytesUsed()
	if active and (irAfterReset > 4194304)
	{
		println("FAIL: irArena.Reset retained too many bytes: " + irAfterReset.str())
		exit(1)
	}

	// Destroying the currently active arena automatically reverts to global arena
	irArena.Destroy()
	if active and (irArena.BytesUsed() != 0)
	{
		println("FAIL: irArena still owns bytes after Destroy")
		exit(1)
	}
	if keptStr != "survived-irArena-destroy"
	{
		println("FAIL: persistent string corrupted after irArena.Destroy")
		exit(1)
	}
	// Allocating now must work on the global arena
	afterGlobal = make([]byte, 1024)
	afterGlobal[0] = 77
	if afterGlobal[0] != 77
	{
		println("FAIL: post-destroy global allocation failed")
		exit(1)
	}
	endBytes = mem.BytesUsed()
	if active and (endBytes > (baseBytes + 4194304))
	{
		println("FAIL: total BytesUsed did not drop after Destroy: base=" + baseBytes.str() + " end=" + endBytes.str())
		exit(1)
	}
}

@unsafe
fn probePersistentAcrossRewind()
{
	mProbe = mem.Mark()
	_ = make([]byte, 5242880)
	_, _ = os.Getenv("PATH")
	_ = os.Setenv("MEH_ARENA_PROBE", "persisted-env")
	r0 = arm64.GPR(0, 64)
	rawSmall = rawAlloc(64)
	rawStore64(rawSmall, 0, 0x1122334455667788)
	rawLarge = rawAlloc(32768)
	rawStore64(rawLarge, 32760, 0x7766554433221100)
	mem.Permanent(fn ()
	{
		persistentMsg = "kept-" + "across-" + "rewind"
	})
	mem.Rewind(mProbe)

	_, _ = os.Getenv("PATH")
	probeVal, probeOk = os.Getenv("MEH_ARENA_PROBE")
	if (!probeOk) or (probeVal != "persisted-env")
	{
		println("FAIL: env overlay lost after mem.Rewind")
		exit(1)
	}
	_ = os.Unsetenv("MEH_ARENA_PROBE")
	r0After = arm64.GPR(0, 64)
	if (r0.number != 0) or (r0After.number != 0) or (r0After.width != 64)
	{
		println("FAIL: arm64 register cache corrupted after mem.Rewind")
		exit(1)
	}
	if (rawLoadU64(rawSmall, 0) != 0x1122334455667788) or (rawLoadU64(rawLarge, 32760) != 0x7766554433221100)
	{
		println("FAIL: rawAlloc memory corrupted after mem.Rewind")
		exit(1)
	}
	rawSmall = rawRealloc(rawSmall, 4096)
	if rawLoadU64(rawSmall, 0) != 0x1122334455667788
	{
		println("FAIL: rawRealloc corrupted data after mem.Rewind")
		exit(1)
	}
	rawFree(rawSmall)
	rawFree(rawLarge)
	if persistentMsg != "kept-across-rewind"
	{
		println("FAIL: mem.Permanent string corrupted after mem.Rewind")
		exit(1)
	}
}

fn main()
{
	active = mem.Active()

	// Probe 1: lazy runtime env state + arm64 register cache + rawAlloc + mem.Permanent
	// initialised INSIDE an arena scope must survive mem.Rewind(m).
	probePersistentAcrossRewind()

	// Probe 2: independent slab-owning arenas (phase ping-pong, warm rewind, reset, destroy)
	testIndependentArenas(active)

	baseMark = mem.Mark()
	before = mem.BytesUsed()

	// Run 5 phases: in arena mode, bytes used must return to baseline after each phase
	sum:int64 = 0
	for p = 0; p < 5; p += 1
	{
		sum += runPhase(p)
		if active
		{
			after = mem.BytesUsed()
			if after > (before + 4194304)
			{
				println("FAIL: arena did not reclaim memory: before=" + before.str() + " after=" + after.str())
				exit(1)
			}
		}
	}

	// Verify nested mark/rewind and stale inner rewind safety (including
	// unzeroed allocation advancing cursor past the old inner mark while a
	// pre-outer direct block remains live).
	liveDirect = make([]byte, 4194304)
	liveDirect[0] = 42
	liveDirect[4194303] = 99
	outer = mem.Mark()
	_ = make([]byte, 5242880)
	inner = mem.Mark()
	_ = make([]byte, 5242880)
	peak = mem.BytesUsed()
	mem.Rewind(outer)
	// Advance chunk cursor past old inner mark without zeroing payload
	_ = make([]byte, 0, 1024)
	// Stale inner rewind must be a safe no-op and leave liveDirect intact
	mem.Rewind(inner)
	if (liveDirect[0] != 42) or (liveDirect[4194303] != 99)
	{
		println("FAIL: stale inner rewind corrupted liveDirect")
		exit(1)
	}
	afterOuter = mem.BytesUsed()
	if active and ((peak <= afterOuter) or (afterOuter > (before + 8388608)))
	{
		println("FAIL: outer rewind did not drop peak=" + peak.str() + " after=" + afterOuter.str())
		exit(1)
	}
	mem.Rewind(baseMark)

	if sum == 0
	{
		println("FAIL: unexpected sum")
		exit(1)
	}
	println("OK active=" + active.str())
}
EOF

# ARM64 Arena mode
"$compiler" build "$tmp/test_arena.meh" --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_arm64"
out=$("$tmp/arena_arm64")
if [ "$out" != "OK active=true" ]; then
	echo "FAIL: arm64 arena output: $out" >&2
	exit 1
fi

# ARM64 ARC mode (safe no-op, zero leaks)
"$compiler" build "$tmp/test_arena.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arc_arm64"
out=$(MEH_LEAK=1 "$tmp/arc_arm64")
if [ "$out" != "OK active=false" ]; then
	echo "FAIL: arm64 arc output: $out" >&2
	exit 1
fi

# AMD64 Arena + ARC cross-compile + Rosetta execution if available
"$compiler" build "$tmp/test_arena.meh" -T darwin/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_amd64"
"$compiler" build "$tmp/test_arena.meh" -T windows/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_win.exe"
if arch -x86_64 "$tmp/arena_amd64" >"$tmp/amd64.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64.out")
	if [ "$out" != "OK active=true" ]; then
		echo "FAIL: darwin/x86_64 arena output: $out" >&2
		exit 1
	fi
fi

# Coroutine bookkeeping (frame-node freelists, worker pools, channels, scheduler
# tables) must survive mem.Rewind() and subsequent bump-arena overwrites.
cat >"$tmp/test_arena_coro.meh" <<'EOF'
@mod main
@inc mem
@inc strings

fn deepTrim(d:int64, s:string) string
{
	if d <= 0
	{
		ret strings.Trim(s)
	}
	ret deepTrim(d - 1, s)
}

fn coroArenaWorker(ch:chan[string])
{
	for round = 0; round < 3; round += 1
	{
		m = mem.Mark()
		chunks = new([][]byte)
		for i = 0; i < 60; i += 1
		{
			b = bytes(100000)
			b[0] = byte(i)
			append(chunks, b)
		}
		_ = deepTrim(8, "  hello  ")
		mem.Rewind(m)
		dirty = bytes(65536)
		for i = 0; i < len(dirty); i += 1
		{
			dirty[i] = byte(0xAA)
		}
		res = deepTrim(8, "  world  ")
		if res != "world"
		{
			println("FAIL: deepTrim after rewind returned " + res)
			exit(1)
		}
	}
	ch <- "coro-ok"
}

fn main()
{
	mOuter = mem.Mark()
	ch = new(chan[string], 1)
	h = co coroArenaWorker(ch)
	wait(h)
	msg = <-ch
	if msg != "coro-ok"
	{
		println("FAIL: unexpected channel msg " + msg)
		exit(1)
	}
	mem.Rewind(mOuter)
	dirty = bytes(65536)
	for i = 0; i < len(dirty); i += 1
	{
		dirty[i] = byte(0x55)
	}
	ch2 = new(chan[string], 1)
	h2 = co coroArenaWorker(ch2)
	wait(h2)
	msg2 = <-ch2
	if msg2 != "coro-ok"
	{
		println("FAIL: unexpected second channel msg " + msg2)
		exit(1)
	}
	println("CORO OK active=" + mem.Active().str())
}
EOF

"$compiler" build "$tmp/test_arena_coro.meh" --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_coro_arm64"
out=$("$tmp/arena_coro_arm64")
if [ "$out" != "CORO OK active=true" ]; then
	echo "FAIL: arm64 arena coro output: $out" >&2
	exit 1
fi

"$compiler" build "$tmp/test_arena_coro.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arc_coro_arm64"
out=$(MEH_LEAK=1 "$tmp/arc_coro_arm64")
if [ "$out" != "CORO OK active=false" ]; then
	echo "FAIL: arm64 arc coro output: $out" >&2
	exit 1
fi

"$compiler" build "$tmp/test_arena_coro.meh" -T darwin/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_coro_amd64"
"$compiler" build "$tmp/test_arena_coro.meh" -T windows/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_coro_win.exe"
if arch -x86_64 "$tmp/arena_coro_amd64" >"$tmp/amd64_coro.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64_coro.out")
	if [ "$out" != "CORO OK active=true" ]; then
		echo "FAIL: darwin/x86_64 arena coro output: $out" >&2
		exit 1
	fi
fi

# Detached os.OnSignal pump and syscall scratch buffers must survive mem.Rewind()
# without disabling the main coroutine's bump-arena reclamation.
cat >"$tmp/test_arena_signal.meh" <<'EOF'
@mod main
@inc mem
@inc os

fn main()
{
	active = mem.Active()
	h, err = os.OnSignal(os.SIGINT, fn (sig:int64) error { ret nil })
	if err != nil
	{
		println("FAIL: OnSignal error: " + err.str())
		exit(1)
	}
	baseBytes = mem.BytesUsed()
	for round = 0; round < 5; round += 1
	{
		m = mem.Mark()
		chunks = new([][]byte)
		for i = 0; i < 60; i += 1
		{
			b = bytes(100000)
			b[0] = byte(i + round)
			append(chunks, b)
		}
		peakBytes = mem.BytesUsed()
		sleep(25)
		mem.Rewind(m)
		afterBytes = mem.BytesUsed()
		if active and ((peakBytes <= afterBytes) or (afterBytes > (baseBytes + 4194304)))
		{
			println("FAIL: signal pump broke arena reclamation: base=" + baseBytes.str() + " peak=" + peakBytes.str() + " after=" + afterBytes.str())
			exit(1)
		}
		dirty = bytes(65536)
		for i = 0; i < len(dirty); i += 1
		{
			dirty[i] = byte(0xCC)
		}
		sleep(25)
	}
	cancelErr = h.Cancel()
	if cancelErr != nil
	{
		println("FAIL: Cancel error: " + cancelErr.str())
		exit(1)
	}
	println("SIG OK active=" + active.str())
}
EOF

"$compiler" build "$tmp/test_arena_signal.meh" --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_sig_arm64"
out=$("$tmp/arena_sig_arm64")
if [ "$out" != "SIG OK active=true" ]; then
	echo "FAIL: arm64 arena signal output: $out" >&2
	exit 1
fi

"$compiler" build "$tmp/test_arena_signal.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arc_sig_arm64"
out=$(MEH_LEAK=1 "$tmp/arc_sig_arm64")
if [ "$out" != "SIG OK active=false" ]; then
	echo "FAIL: arm64 arc signal output: $out" >&2
	exit 1
fi

"$compiler" build "$tmp/test_arena_signal.meh" -T darwin/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_sig_amd64"
"$compiler" build "$tmp/test_arena_signal.meh" -T windows/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/arena_sig_win.exe"
if arch -x86_64 "$tmp/arena_sig_amd64" >"$tmp/amd64_sig.out" 2>/dev/null; then
	out=$(cat "$tmp/amd64_sig.out")
	if [ "$out" != "SIG OK active=true" ]; then
		echo "FAIL: darwin/x86_64 arena signal output: $out" >&2
		exit 1
	fi
fi

echo "PASS: arena_scope_test.sh"
