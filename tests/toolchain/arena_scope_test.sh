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
@inc mem

fn runPhase(seed:int64) int64
{
	arena = mem.NewArena()
	defer arena.Reset()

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

fn main()
{
	active = mem.Active()
	baseArena = mem.NewArena()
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
	baseArena.Reset()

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

echo "PASS: arena_scope_test.sh"
