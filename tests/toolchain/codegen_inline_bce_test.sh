#!/bin/sh
set -eu

MEHC="${1:-./mehc}"
STDLIB="${2:-./stdlib}"

if [ -z "${MEH_PLUGIN_DIR:-}" ]; then
	if [ -n "${XDG_CACHE_HOME:-}" ] && [ -d "$XDG_CACHE_HOME/meh/plugins" ]; then
		export MEH_PLUGIN_DIR="$XDG_CACHE_HOME/meh/plugins"
	elif [ -d "$HOME/.cache/meh/plugins" ]; then
		export MEH_PLUGIN_DIR="$HOME/.cache/meh/plugins"
	fi
fi

ROOT="${TMPDIR:-/tmp/meh-build}/codegen-inline-bce-test.$$"
rm -rf "$ROOT"
mkdir -p "$ROOT/app" "$ROOT/oob1" "$ROOT/oob2" "$ROOT/oob3" "$ROOT/oob4" "$ROOT/oob5" "$ROOT/cache"
trap 'rm -rf "$ROOT"' EXIT

export TMPDIR="$ROOT"
export MEH_CACHE_DIR="$ROOT/cache"
export XDG_CACHE_HOME="$ROOT/cache"

cat >"$ROOT/app/helpers.meh" <<'EOF'
@mod main

fn ppRawLoad8(ptr:uint64, off:int64) byte
{
	unsafe
	{
		ret byte(rawLoad8(ptr, off))
	}
}

fn ppRawStore8(ptr:uint64, off:int64, val:byte)
{
	unsafe
	{
		rawStore8(ptr, off, val)
	}
}

fn bitWord(idx:int64) int64
{
	ret idx >> 6
}

fn bitMask(idx:int64) uint64
{
	ret uint64(1) << uint64(idx & 63)
}

fn isIdentByte(b:byte) bool
{
	ret (b >= byte('a') and b <= byte('z')) or b == byte('_')
}

fn clampByte(v:int64) int64
{
	if v < 0
	{
		ret 0
	}
	if v > 255
	{
		ret 255
	}
	ret v
}
EOF

cat >"$ROOT/app/main.meh" <<'EOF'
@mod main

class Holder
{
	vals:[]int64
	buf:uint64
}

fn useHelpers(h:Holder, src:[]byte) int64
{
	for i = 0; i < len(src); i += 1
	{
		ppRawStore8(h.buf, i, src[i])
	}
	acc = int64(0)
	for i = 0; i < len(src); i += 1
	{
		b = ppRawLoad8(h.buf, i)
		if isIdentByte(b)
		{
			acc += int64(b)
		}
		acc += bitWord(i * 64 + 7)
		if (bitMask(i) & uint64(1)) != 0
		{
			acc += 1
		}
		acc += clampByte(i - 2)
	}
	if len(src) >= 2
	{
		acc += int64(ppRawLoad8(h.buf, 0 + 1))
	}
	ret acc
}

fn sumIntsBCE(s:[]int64) int64
{
	total = int64(0)
	for i = 0; i < len(s); i += 1
	{
		s[i] = s[i] + 1
		total += s[i]
	}
	ret total
}

fn sumStringBCE(text:string) int64
{
	total = int64(0)
	for i = 0; i < len(text); i += 1
	{
		total += int64(text[i])
	}
	ret total
}

fn sumFieldBCE(h:Holder) int64
{
	total = int64(0)
	for i = 0; i < len(h.vals); i += 1
	{
		total += h.vals[i]
	}
	ret total
}

fn main()
{
	raw = uint64(0)
	unsafe
	{
		raw = rawAlloc(16)
	}
	h = new Holder
	h.buf = raw
	h.vals = [10, 20, 30, 40]
	src = make([]byte, 4)
	src[0] = byte('a')
	src[1] = byte('_')
	src[2] = byte('z')
	src[3] = byte('!')
	r1 = useHelpers(h, src)
	// ident bytes: 'a'(97) + '_'(95) + 'z'(122) = 314
	// bitWord(7,71,135,199) = 0+1+2+3 = 6
	// bitMask(0..3) & 1 != 0 -> only i=0 -> +1
	// clampByte(-2,-1,0,1) = 0+0+0+1 = 1
	// ppRawLoad8(h.buf, 1) = '_'(95)
	// total = 314 + 6 + 1 + 1 + 95 = 417
	nums = [1, 2, 3, 4]
	r2 = sumIntsBCE(nums) // 2+3+4+5 = 14
	r3 = sumStringBCE("ABC") // 65+66+67 = 198
	r4 = sumFieldBCE(h) // 10+20+30+40 = 100
	unsafe
	{
		rawFree(raw)
	}
	println(r1.str() + " " + r2.str() + " " + r3.str() + " " + r4.str())
}
EOF

# Negative BCE soundness tests: bounds traps MUST still fire.
cat >"$ROOT/oob1/main.meh" <<'EOF'
@mod main

fn main()
{
	s = [1, 2, 3]
	acc = int64(0)
	for i = 0; i < len(s); i += 1
	{
		acc += s[i + 1]
	}
	println(acc.str())
}
EOF

cat >"$ROOT/oob2/main.meh" <<'EOF'
@mod main

fn aliased(a:[]int64, b:[]int64) int64
{
	acc = int64(0)
	for i = 0; i < len(a); i += 1
	{
		clear(b)
		acc += a[i]
	}
	ret acc
}

fn main()
{
	s = [1, 2, 3]
	println(aliased(s, s).str())
}
EOF

cat >"$ROOT/oob3/main.meh" <<'EOF'
@mod main

fn main()
{
	s = [1, 2, 3]
	acc = int64(0)
	for i = 0; i < len(s); i += 1
	{
		i += 10
		acc += s[i]
	}
	println(acc.str())
}
EOF

# Aliased 1-hop class field reassignment MUST NOT elide bounds check.
cat >"$ROOT/oob4/main.meh" <<'EOF'
@mod main

class Holder
{
	vals:[]int64
}

fn aliasedField(a:Holder, b:Holder) int64
{
	acc = int64(0)
	for i = 0; i < len(a.vals); i += 1
	{
		b.vals = new([]int64)
		acc += a.vals[i]
	}
	ret acc
}

fn main()
{
	h = new Holder
	h.vals = [1, 2, 3]
	println(aliasedField(h, h).str())
}
EOF

# Scalar-signature callee mutating a global field MUST NOT be treated as pure.
cat >"$ROOT/oob5/main.meh" <<'EOF'
@mod main

class Holder
{
	vals:[]int64
}

mut globalHolder:Holder = nil

fn touch(x:int64) int64
{
	globalHolder.vals = new([]int64)
	ret x
}

fn viaGlobal(h:Holder) int64
{
	acc = int64(0)
	for i = 0; i < len(h.vals); i += 1
	{
		_ = touch(i)
		acc += h.vals[i]
	}
	ret acc
}

fn main()
{
	h = new Holder
	h.vals = [1, 2, 3]
	globalHolder = h
	println(viaGlobal(h).str())
}
EOF

check_disasm_absent() {
	obj="$1"
	fn_sym="$2"
	forbidden="$3"
	body=$(objdump -dr "$obj" | awk -v sym="<${fn_sym}>:$" '
		$0 ~ sym { active = 1; next }
		active && /^[0-9a-f]+ <[^>]+>:$/ { active = 0 }
		active { print }
	')
	if [ -z "$body" ]; then
		echo "FAIL: function symbol $fn_sym not found in $obj"
		exit 1
	fi
	if printf '%s\n' "$body" | grep -E 'BRANCH|callq|	bl	' | grep -q "$forbidden"; then
		echo "FAIL: $fn_sym in $obj still calls $forbidden"
		printf '%s\n' "$body" | grep -E 'BRANCH|callq|	bl	' | grep "$forbidden"
		exit 1
	fi
}

# 1. Host ARM64 -O aggressive (ARC + leakcheck + object disassembly)
"$MEHC" build "$ROOT/app" -o "$ROOT/app-arm64-agg" --stdlib "$STDLIB" -O aggressive --static-runtime --static-stdlib
out=$(MEH_LEAK=1 "$ROOT/app-arm64-agg" 2>&1)
if [ "$out" != "417 14 198 100" ]; then
	echo "FAIL: ARM64 aggressive output mismatch: got '$out'"
	exit 1
fi

"$MEHC" build "$ROOT/app" -o "$ROOT/app-arm64-agg.o" -c --stdlib "$STDLIB" -O aggressive
# Verify tiny leaf helpers are inlined and BCE removed bounds calls on ARM64.
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "_ppRawLoad8"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "_ppRawStore8"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "_bitWord"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "_bitMask"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "_isIdentByte"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "_clampByte"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_useHelpers" "listBounds"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_sumIntsBCE" "listBounds"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_sumStringBCE" "strBounds"
check_disasm_absent "$ROOT/app-arm64-agg.o" "_sumFieldBCE" "listBounds"

# 2. Host ARM64 --memory=arena -O balanced
"$MEHC" build "$ROOT/app" -o "$ROOT/app-arm64-arena" --stdlib "$STDLIB" --memory=arena --static-runtime --static-stdlib
out=$("$ROOT/app-arm64-arena")
if [ "$out" != "417 14 198 100" ]; then
	echo "FAIL: ARM64 arena output mismatch: got '$out'"
	exit 1
fi

# 3. Negative BCE soundness tests MUST trap cleanly on ARM64 -O aggressive
for idx in 1 2 3 4 5; do
	"$MEHC" build "$ROOT/oob$idx" -o "$ROOT/oob$idx-arm64" --stdlib "$STDLIB" -O aggressive --static-runtime --static-stdlib
	if "$ROOT/oob$idx-arm64" >/dev/null 2>&1; then
		echo "FAIL: oob$idx did NOT trap on ARM64 -O aggressive!"
		exit 1
	fi
done

# 4. darwin/x86_64 -O aggressive (Rosetta + disassembly checks)
"$MEHC" build "$ROOT/app" -o "$ROOT/app-amd64-agg" --stdlib "$STDLIB" -T darwin/x86_64 -O aggressive --strip=never --static-runtime --static-stdlib
if arch -x86_64 /usr/bin/true 2>/dev/null; then
	out=$(MEH_LEAK=1 arch -x86_64 "$ROOT/app-amd64-agg" 2>&1)
	if [ "$out" != "417 14 198 100" ]; then
		echo "FAIL: darwin/x86_64 aggressive output mismatch: got '$out'"
		exit 1
	fi
fi
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.useHelpers" "ppRawLoad8"
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.useHelpers" "ppRawStore8"
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.useHelpers" "bitWord"
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.useHelpers" "bitMask"
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.useHelpers" "isIdentByte"
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.sumIntsBCE" "listBounds"
check_disasm_absent "$ROOT/app-amd64-agg" "_meh.private.main.sumFieldBCE" "listBounds"

# Negative BCE soundness checks on darwin/x86_64
if arch -x86_64 /usr/bin/true 2>/dev/null; then
	for idx in 2 4 5; do
		"$MEHC" build "$ROOT/oob$idx" -o "$ROOT/oob$idx-amd64" --stdlib "$STDLIB" -T darwin/x86_64 -O aggressive --static-runtime --static-stdlib
		if arch -x86_64 "$ROOT/oob$idx-amd64" >/dev/null 2>&1; then
			echo "FAIL: oob$idx did NOT trap on darwin/x86_64 -O aggressive!"
			exit 1
		fi
	done
fi

# 5. windows/x86_64 compile check
"$MEHC" build "$ROOT/app" -o "$ROOT/app-win.exe" --stdlib "$STDLIB" -T windows/x86_64 -O aggressive --static-runtime --static-stdlib

echo "PASS: codegen_inline_bce_test.sh"
