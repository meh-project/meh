#!/bin/sh
set -eu

MEHC="${1:-./mehc}"
STDLIB="${2:-./stdlib}"
export MEH_PLUGIN_DIR="${MEH_PLUGIN_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/meh/plugins}"
TMP_BASE="${TMPDIR:-/tmp/meh-build}"
mkdir -p "$TMP_BASE"
WORK="$(mktemp -d "$TMP_BASE/meh-borrow-view.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

export TMPDIR="$WORK"
export MEH_CACHE_DIR="$WORK/cache"
export XDG_CACHE_HOME="$WORK/cache"

cat > "$WORK/test_ok.meh" <<'EOF'
@mod main
@inc mem

class Token
{
	text:string
	kind:int64

	fn init(text:string, kind:int64)
	{
		self.text = text
		self.kind = kind
	}
}

class TypeInfo
{
	name:string
	size:int64

	fn init(name:string, size:int64)
	{
		self.name = name
		self.size = size
	}
}

class TokenStream
{
	tokens:[]Token

	fn init()
	{
		self.tokens = new([]Token)
	}

	fn add(text:string, kind:int64)
	{
		append(self.tokens, new Token(text, kind))
	}

	fn textAt(pos:int64) borrow(self) string
	{
		if (pos < 0) or (pos >= len(self.tokens))
		{
			ret ""
		}
		ret self.tokens[pos].text
	}
}

class LookupScope
{
	parent:LookupScope
	entries:map[string]string

	fn init(parent:LookupScope)
	{
		self.parent = parent
		self.entries = new(map[string]string)
	}

	fn set(k:string, v:string)
	{
		self.entries[k] = v
	}

	fn lookup(name:borrow string) borrow(self) string, bool
	{
		v, ok = self.entries[name]
		if ok
		{
			ret v, true
		}
		if self.parent != nil
		{
			ret self.parent.lookup(name)
		}
		ret "", false
	}

	fn lookupViaLocal(name:borrow string) borrow(self) string, bool
	{
		v, ok = self.entries[name]
		if ok
		{
			ret v, true
		}
		if self.parent != nil
		{
			pv, pok = self.parent.lookup(name)
			if pok
			{
				ret pv, true
			}
		}
		ret "", false
	}
}

class Parser
{
	stream:TokenStream
	tokens:[]Token
	types:map[string]TypeInfo
	name:string
	rawBytes:[]byte
	pos:int64
	lastNoUniqueAddr:bool

	fn init(name:string)
	{
		self.stream = new TokenStream
		self.tokens = new([]Token)
		self.types = new(map[string]TypeInfo)
		self.name = name
		self.rawBytes = strbytes("fn main")
		self.pos = 0
		self.lastNoUniqueAddr = false
	}

	fn addToken(text:string, kind:int64)
	{
		append(self.tokens, new Token(text, kind))
		self.stream.add(text, kind)
	}

	fn addType(name:string, size:int64)
	{
		self.types[name] = new TypeInfo(name, size)
	}

	fn hasMore() bool
	{
		ret self.pos < len(self.tokens)
	}

	fn getName() borrow(self) string
	{
		ret self.name
	}

	fn getTokens() borrow(self) []Token
	{
		ret self.tokens
	}

	fn peekToken() borrow(self) Token
	{
		if self.pos >= len(self.tokens)
		{
			ret nil
		}
		ret self.tokens[self.pos]
	}

	fn peekText() borrow(self) string
	{
		if self.pos >= len(self.tokens)
		{
			ret ""
		}
		ret self.tokens[self.pos].text
	}

	fn peekAtText(offset:int64) borrow(self) string
	{
		idx = self.pos + offset
		if idx < 0 or idx >= len(self.tokens)
		{
			ret ""
		}
		ret self.tokens[idx].text
	}

	fn lookupType(name:borrow string) borrow(self) TypeInfo
	{
		t, ok = self.types[name]
		if ok
		{
			ret t
		}
		ret nil
	}

	fn peekViaLocal() borrow(self) string
	{
		if self.pos >= len(self.tokens)
		{
			ret ""
		}
		tok = self.tokens[self.pos]
		ret tok.text
	}

	fn peekStreamText() borrow(self) string
	{
		ret self.stream.textAt(self.pos)
	}

	fn advance()
	{
		if self.pos < len(self.tokens)
		{
			self.pos += 1
		}
	}

	fn checkPathSensitiveNLL() int64
	{
		hits = int64(0)
		// 1. if / else if branch mutation with sibling scope reusing local name
		if self.hasMore()
		{
			t2 = self.peekStreamText()
			if t2 == "noreturn"
			{
				hits += 1
			}
			else if t2 == "main"
			{
				self.lastNoUniqueAddr = true
				hits += 10
			}
		}
		if self.hasMore()
		{
			t2 = self.peekStreamText()
			if len(t2) > 0
			{
				hits += 1
			}
		}
		// 2. Terminating if branches (continue / break / ret) before later reads
		savedPos = self.pos
		self.pos = 0
		for i = 0; i < 3; i += 1
		{
			txt = self.peekStreamText()
			if txt == "fn"
			{
				self.advance()
				hits += 100
				continue
			}
			if txt == "main"
			{
				self.advance()
				hits += 1000
				break
			}
			hits += len(txt)
		}
		// 3. Match case terminating with ret before later read
		res = self.checkMatchRet()
		hits += res
		self.pos = savedPos
		ret hits
	}

	fn checkMatchRet() int64
	{
		txt = self.peekStreamText()
		match txt
		{
			case "ret":
			{
				self.advance()
				ret 5
			}
			default:
			{
				self.advance()
				ret 7
			}
		}
		ret len(txt)
	}
}

fn isKeyword(s:borrow string) bool
{
	ret s == "fn" or s == "class" or s == "ret"
}

fn sumReadOnlyLengths(items:[]string) int64
{
	total = int64(0)
	for s = items
	{
		total += len(s)
	}
	ret total
}

fn sumTokenKinds(tokens:[]Token) int64
{
	total = int64(0)
	for tok = tokens
	{
		total += tok.kind + len(tok.text)
	}
	ret total
}

mut globalWords:[]string = nil

class ListClearer
{
	tag:int64

	fn init()
	{
		self.tag = 1
	}

	// Does not mutate self, but mutates its slice argument!
	fn clearList(items:[]string)
	{
		clear(items)
	}

	// Does not mutate self and takes 0 args, but mutates a global slice!
	fn clearGlobal()
	{
		clear(globalWords)
	}

	// Custom has() method that mutates a global slice — must not bypass body check.
	fn has() bool
	{
		clear(globalWords)
		ret false
	}

	// Custom contains() method that mutates its slice arg — must not bypass body check.
	fn contains(items:[]string) bool
	{
		clear(items)
		ret false
	}
}

fn checkClearDuringLoopArg(c:ListClearer, items:[]string) int64
{
	total = int64(0)
	for x = items
	{
		c.clearList(items)
		total += len(x)
	}
	ret total
}

fn checkClearDuringLoopGlobal(c:ListClearer, items:[]string) int64
{
	total = int64(0)
	for x = items
	{
		c.clearGlobal()
		total += len(x)
	}
	ret total
}

fn checkClearDuringLoopCustomHas(c:ListClearer, items:[]string) int64
{
	total = int64(0)
	for x = items
	{
		_ = c.has()
		total += len(x)
	}
	ret total
}

fn checkClearDuringLoopCustomContains(c:ListClearer, items:[]string) int64
{
	total = int64(0)
	for x = items
	{
		_ = c.contains(items)
		total += len(x)
	}
	ret total
}

fn main()
{
	p = new Parser("unit")
	p.addToken("fn", 1)
	p.addToken("main", 2)
	p.addToken("ret", 3)
	p.addType("int64", 8)
	p.addType("string", 32)

	// Multiple concurrent read-only calls while borrow(self) is live.
	if true
	{
		nm = p.getName()
		t0 = p.peekText()
		t1 = p.peekAtText(1)
		t2 = p.peekAtText(2)
		eof = p.peekAtText(9)
		tok = p.peekToken()
		toks = p.getTokens()
		if nm != "unit" or t0 != "fn" or t1 != "main" or t2 != "ret" or eof != ""
		{
			eprintln("FAIL: peekText mismatch")
			exit(1)
		}
		if tok == nil or tok.kind != 1 or len(toks) != 3 or !p.hasMore()
		{
			eprintln("FAIL: peekToken/getTokens mismatch")
			exit(2)
		}
		if !isKeyword(t0) or isKeyword(t1)
		{
			eprintln("FAIL: borrow string helper mismatch")
			exit(3)
		}
		ti = p.lookupType("int64")
		missing = p.lookupType("nope")
		if ti == nil or ti.size != 8 or missing != nil
		{
			eprintln("FAIL: lookupType mismatch")
			exit(4)
		}
	}

	// After borrow scope ends, mutation is allowed again.
	p.advance()
	if p.peekText() != "main" or p.peekViaLocal() != "main"
	{
		eprintln("FAIL: advance after borrow scope")
		exit(5)
	}

	// Last-use borrow scoping: binding a borrowed getter to a local and then
	// mutating the receiver once the local is no longer read must succeed.
	s = p.peekText()
	if s == "main"
	{
		p.advance()
	}
	s = p.peekText()
	if s != "ret"
	{
		eprintln("FAIL: last-use borrow scoping mismatch")
		exit(23)
	}
	// Rewind pos to test loop-local borrow + mutation across iterations.
	p.pos = 0
	seen = int64(0)
	for p.hasMore()
	{
		cur = p.peekText()
		if len(cur) > 0
		{
			seen += len(cur)
			p.advance()
		}
	}
	if seen != (2 + 4 + 3)
	{
		eprintln("FAIL: loop-local borrow scoping mismatch")
		exit(24)
	}
	p.pos = 1

	// Chained borrow(self) delegation + recursive multi-return lookup + path-sensitive NLL.
	if p.peekStreamText() != "main"
	{
		eprintln("FAIL: chained peekStreamText mismatch")
		exit(25)
	}
	nllHits = p.checkPathSensitiveNLL()
	if (!p.lastNoUniqueAddr) or (nllHits != (10 + 1 + 100 + 1000 + 5))
	{
		eprintln("FAIL: path-sensitive NLL mismatch: " + nllHits.str())
		exit(26)
	}
	rootScope = new LookupScope(nil)
	rootScope.set("outer", "val-outer")
	childScope = new LookupScope(rootScope)
	childScope.set("inner", "val-inner")
	lv1, lok1 = childScope.lookup("outer")
	lv2, lok2 = childScope.lookupViaLocal("outer")
	if (!lok1) or (lv1 != "val-outer") or (!lok2) or (lv2 != "val-outer")
	{
		eprintln("FAIL: chained recursive lookup mismatch")
		exit(27)
	}
	// After last read of borrowed multi-return results, mutating childScope is allowed.
	childScope.set("added", "ok")

	// Read-only for-loop ARC elision over []string and []Token.
	words = ["alpha", "beta", "gamma"]
	if sumReadOnlyLengths(words) != 14
	{
		eprintln("FAIL: sumReadOnlyLengths")
		exit(6)
	}
	if sumTokenKinds(p.tokens) != (1 + 2 + 2 + 4 + 3 + 3)
	{
		eprintln("FAIL: sumTokenKinds")
		exit(7)
	}

	// Zero-copy strView on []byte and string.
	buf = strbytes("fn main ret class")
	src = "fn main ret class"
	keywords = new(map[string]int64)
	keywords["fn"] = 10
	keywords["ret"] = 20
	keywords["class"] = 30

	if true
	{
		v0 = strView(buf, 0, 2)
		v1 = strView(buf, 3, 4)
		v2 = strView(src, 8, 3)
		v3 = strView(src, 12, 99)
		vEmpty1 = strView(buf, -1, 2)
		vEmpty2 = strView(buf, 100, 2)
		vEmpty3 = strView(buf, 0, 0)
		if v0 != "fn" or v1 != "main" or v2 != "ret" or v3 != "class"
		{
			eprintln("FAIL: strView contents")
			exit(8)
		}
		if len(v0) != 2 or v0[0] != 102 or v0[1] != 110
		{
			eprintln("FAIL: strView len/index")
			exit(9)
		}
		if len(vEmpty1) != 0 or len(vEmpty2) != 0 or len(vEmpty3) != 0
		{
			eprintln("FAIL: strView empty clamping")
			exit(10)
		}
		if !isKeyword(v0) or isKeyword(v1) or !isKeyword(v2) or !isKeyword(v3)
		{
			eprintln("FAIL: strView borrow string param")
			exit(11)
		}
		val0, ok0 = keywords[v0]
		val1, ok1 = keywords[v1]
		val2, ok2 = keywords[v2]
		if !ok0 or val0 != 10 or ok1 or !ok2 or val2 != 20
		{
			eprintln("FAIL: strView map lookup")
			exit(12)
		}
		if strView(buf, 0, 2) != strView(src, 0, 2)
		{
			eprintln("FAIL: concurrent strView equality")
			exit(13)
		}
		// Field-sourced strView must release its owned field temporary without leaking.
		fv1 = strView(p.name, 0, 2)
		fv2 = strView(p.rawBytes, 3, 4)
		if fv1 != "un" or fv2 != "main"
		{
			eprintln("FAIL: field strView contents")
			exit(17)
		}
		// Narrow negative count must clamp to empty rather than zero-extending.
		neg32 = int32(0) - int32(1)
		vNeg = strView(buf, int32(0), neg32)
		if len(vNeg) != 0
		{
			eprintln("FAIL: narrow negative strView count")
			exit(22)
		}
	}

	// Non-mutating receiver methods that mutate arguments or globals must NOT
	// trigger read-only loop ARC elision (which would UAF x mid-iteration).
	clearer = new ListClearer
	dyn1 = ["alpha" + "_1", "beta" + "_2"]
	if checkClearDuringLoopArg(clearer, dyn1) != 7
	{
		eprintln("FAIL: checkClearDuringLoopArg")
		exit(18)
	}
	dyn2 = ["gamma" + "_1", "delta" + "_2"]
	globalWords = dyn2
	if checkClearDuringLoopGlobal(clearer, dyn2) != 7
	{
		eprintln("FAIL: checkClearDuringLoopGlobal")
		exit(19)
	}
	dyn3 = ["epsilon" + "_1", "zeta" + "_2"]
	globalWords = dyn3
	if checkClearDuringLoopCustomHas(clearer, dyn3) != 9
	{
		eprintln("FAIL: checkClearDuringLoopCustomHas")
		exit(20)
	}
	dyn4 = ["theta" + "_1", "iota" + "_2"]
	if checkClearDuringLoopCustomContains(clearer, dyn4) != 7
	{
		eprintln("FAIL: checkClearDuringLoopCustomContains")
		exit(21)
	}
	globalWords = nil

	// Owned copy via str(view) survives buffer mutation.
	owned = ""
	if true
	{
		v = strView(buf, 3, 4)
		owned = str(v)
	}
	buf[3] = 88
	if owned != "main"
	{
		eprintln("FAIL: str(view) owned copy mutated: " + owned)
		exit(14)
	}

	// Prove zero arena allocations in a hot strView + map probe loop.
	if mem.Active()
	{
		before = mem.BytesUsed()
		hits = int64(0)
		for i = 0; i < 1000; i += 1
		{
			v = strView(src, 0, 2)
			if v == "fn" and isKeyword(v)
			{
				val, ok = keywords[v]
				if ok
				{
					hits += val
				}
			}
		}
		after = mem.BytesUsed()
		if hits != 10000
		{
			eprintln("FAIL: strView loop hits")
			exit(15)
		}
		if after != before
		{
			eprintln("FAIL: strView allocated bytes: " + (after - before).str())
			exit(16)
		}
	}

	println("OK")
}
EOF

# 1. ARM64 ARC with leak tracking
"$MEHC" build --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_ok.meh" -o "$WORK/bin_arc_arm64"
out="$(MEH_LEAK=1 "$WORK/bin_arc_arm64" 2>&1)"
[ "$out" = "OK" ] || { echo "FAIL arm64 ARC output: $out" >&2; exit 1; }

# 2. ARM64 Arena (also verifies 0 bytes allocated in strView loop)
"$MEHC" build --memory=arena --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_ok.meh" -o "$WORK/bin_arena_arm64"
out="$("$WORK/bin_arena_arm64")"
[ "$out" = "OK" ] || { echo "FAIL arm64 Arena output: $out" >&2; exit 1; }

# 3. Compile-time rejection checks
expect_fail() {
	name="$1"
	file="$2"
	needle="$3"
	if "$MEHC" check --stdlib "$STDLIB" "$file" > "$WORK/$name.out" 2>&1; then
		echo "FAIL: expected check failure for $name" >&2
		cat "$WORK/$name.out" >&2
		exit 1
	fi
	if ! grep -q "$needle" "$WORK/$name.out"; then
		echo "FAIL: expected '$needle' for $name, got:" >&2
		cat "$WORK/$name.out" >&2
		exit 1
	fi
}

cat > "$WORK/neg_mutate_while_borrowed.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn main()
{
	p = new P
	s = p.getName()
	p.advance()
	println(s)
}
EOF
expect_fail "mutate_while_borrowed" "$WORK/neg_mutate_while_borrowed.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_return_view.meh" <<'EOF'
@mod main
fn bad(buf:[]byte) borrow(buf) string
{
	ret strView(buf, 0, 1)
}
fn main() { b = strbytes("hi"); println(bad(b)) }
EOF
expect_fail "return_view" "$WORK/neg_return_view.meh" "strView cannot be returned"

cat > "$WORK/neg_pass_view_owned.meh" <<'EOF'
@mod main
fn takeOwned(s:string) { println(s) }
fn main()
{
	buf = strbytes("hi")
	v = strView(buf, 0, 2)
	takeOwned(v)
}
EOF
expect_fail "pass_view_owned" "$WORK/neg_pass_view_owned.meh" "strView cannot be passed to an owning string parameter"

cat > "$WORK/neg_mutate_view_buf.meh" <<'EOF'
@mod main
fn main()
{
	buf = strbytes("hi")
	v = strView(buf, 0, 2)
	append(buf, byte(33))
	println(v)
}
EOF
expect_fail "mutate_view_buf" "$WORK/neg_mutate_view_buf.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_map_key_view.meh" <<'EOF'
@mod main
fn main()
{
	buf = strbytes("hi")
	m = new(map[string]int64)
	v = strView(buf, 0, 2)
	m[v] = 1
}
EOF
expect_fail "map_key_view" "$WORK/neg_map_key_view.meh" "borrowed value cannot escape"

cat > "$WORK/neg_reassign_view.meh" <<'EOF'
@mod main
fn main()
{
	buf = strbytes("hi")
	prev:borrow string = "a"
	v = strView(buf, 0, 2)
	prev = v
	println(prev)
}
EOF
expect_fail "reassign_view" "$WORK/neg_reassign_view.meh" "strView cannot be assigned to an existing variable"

cat > "$WORK/neg_sneaky_slice_alias.meh" <<'EOF'
@mod main
class P
{
	items:[]int64
	name:string
	fn init() { self.items = [1, 2]; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn sneaky() int64
	{
		xs = self.items
		append(xs, 3)
		ret len(xs)
	}
}
fn main()
{
	p = new P
	s = p.getName()
	_ = p.sneaky()
	println(s)
}
EOF
expect_fail "sneaky_slice_alias" "$WORK/neg_sneaky_slice_alias.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_sneaky_self_alias.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn sneaky() int64
	{
		q = self
		r = q
		r.pos += 1
		ret r.pos
	}
}
fn main()
{
	p = new P
	s = p.getName()
	_ = p.sneaky()
	println(s)
}
EOF
expect_fail "sneaky_self_alias" "$WORK/neg_sneaky_self_alias.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_sneaky_custom_has_alias.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn has() bool
	{
		self.pos += 1
		ret true
	}
	fn sneaky() bool
	{
		q = self
		ret q.has()
	}
}
fn main()
{
	p = new P
	s = p.getName()
	_ = p.sneaky()
	println(s)
}
EOF
expect_fail "sneaky_custom_has_alias" "$WORK/neg_sneaky_custom_has_alias.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_list_lit_view.meh" <<'EOF'
@mod main
fn main()
{
	buf = strbytes("hi")
	v = strView(buf, 0, 2)
	xs = [v]
	println(xs[0])
}
EOF
expect_fail "list_lit_view" "$WORK/neg_list_lit_view.meh" "borrowed value cannot escape"

cat > "$WORK/neg_map_lit_view.meh" <<'EOF'
@mod main
fn main()
{
	buf = strbytes("hi")
	v = strView(buf, 0, 2)
	m = map[string]int64{v: 1}
	println(len(m).str())
}
EOF
expect_fail "map_lit_view" "$WORK/neg_map_lit_view.meh" "borrowed value cannot escape"

cat > "$WORK/neg_struct_lit_view.meh" <<'EOF'
@mod main
struct Box { s:string }
fn main()
{
	buf = strbytes("hi")
	v = strView(buf, 0, 2)
	b = new Box{s: v}
	println(b.s)
}
EOF
expect_fail "struct_lit_view" "$WORK/neg_struct_lit_view.meh" "borrowed value cannot escape"

cat > "$WORK/neg_tuple_lit_view.meh" <<'EOF'
@mod main
fn main()
{
	buf = strbytes("hi")
	v = strView(buf, 0, 2)
	t = (v, 1)
	a, _ = t
	println(a)
}
EOF
expect_fail "tuple_lit_view" "$WORK/neg_tuple_lit_view.meh" "borrowed value cannot escape"

cat > "$WORK/neg_mutate_after_map_lookup_return.meh" <<'EOF'
@mod main
class Info { v:int64 }
class Store
{
	items:map[string]Info
	fn init() { self.items = new(map[string]Info) }
	fn bad(k:borrow string) borrow(self) Info
	{
		t, ok = self.items[k]
		delete(self.items, k)
		if ok { ret t }
		ret nil
	}
}
fn main() { s = new Store; _ = s.bad("a") }
EOF
expect_fail "mutate_after_map_lookup_return" "$WORK/neg_mutate_after_map_lookup_return.meh" "borrowed result must return its source parameter 'self'"

cat > "$WORK/neg_helper_mutate_before_return.meh" <<'EOF'
@mod main
class P
{
	name:string
	fn init() { self.name = "a" }
	fn bad() borrow(self) string
	{
		t = self.name
		clobber(self)
		ret t
	}
}
fn clobber(p:P) { p.name = "b" }
fn main() { p = new P; _ = p.bad() }
EOF
expect_fail "helper_mutate_before_return" "$WORK/neg_helper_mutate_before_return.meh" "borrowed result must return its source parameter 'self'"

cat > "$WORK/neg_loop_carried_borrow.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn main()
{
	p = new P
	s = p.getName()
	for i = 0; i < 2; i += 1
	{
		if s == "a"
		{
			p.advance()
		}
	}
}
EOF
expect_fail "loop_carried_borrow" "$WORK/neg_loop_carried_borrow.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_defer_keeps_borrow_live.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn main()
{
	p = new P
	s = p.getName()
	defer println(s)
	p.advance()
}
EOF
expect_fail "defer_keeps_borrow_live" "$WORK/neg_defer_keeps_borrow_live.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_same_stmt_borrow_mutate.meh" <<'EOF'
@mod main
class P
{
	name:string
	fn init() { self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn setName(v:borrow string) { self.name = v + "" }
}
fn main()
{
	p = new P
	s = p.getName()
	p.setName(s)
}
EOF
expect_fail "same_stmt_borrow_mutate" "$WORK/neg_same_stmt_borrow_mutate.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_if_then_use_after_borrow.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn main()
{
	p = new P
	s = p.getName()
	if s == "a"
	{
		p.advance()
	}
	println(s)
}
EOF
expect_fail "if_then_use_after_borrow" "$WORK/neg_if_then_use_after_borrow.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_chained_wrong_source.meh" <<'EOF'
@mod main
class Helper
{
	fn pick(x:string) borrow(x) string { ret x }
}
class Owner
{
	helper:Helper
	fn init() { self.helper = new Helper }
	fn bad() borrow(self) string
	{
		local = "temp" + "!"
		ret self.helper.pick(local)
	}
}
fn main() { o = new Owner; _ = o.bad() }
EOF
expect_fail "chained_wrong_source" "$WORK/neg_chained_wrong_source.meh" "borrowed result must return its source parameter 'self'"

cat > "$WORK/neg_chained_fresh_temp.meh" <<'EOF'
@mod main
class Inner
{
	name:string
	fn init() { self.name = "a" }
	fn get() borrow(self) string { ret self.name }
}
class Owner
{
	fn bad() borrow(self) string
	{
		ret (new Inner).get()
	}
}
fn main() { o = new Owner; _ = o.bad() }
EOF
expect_fail "chained_fresh_temp" "$WORK/neg_chained_fresh_temp.meh" "borrowed result must return its source parameter 'self'"

cat > "$WORK/neg_chained_mutate_before_return.meh" <<'EOF'
@mod main
class Inner
{
	name:string
	fn init() { self.name = "a" }
	fn get() borrow(self) string { ret self.name }
}
class Owner
{
	inner:Inner
	fn init() { self.inner = new Inner }
	fn bad() borrow(self) string
	{
		s = self.inner.get()
		self.inner = new Inner
		ret s
	}
}
fn main() { o = new Owner; _ = o.bad() }
EOF
expect_fail "chained_mutate_before_return" "$WORK/neg_chained_mutate_before_return.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_break_used_after_loop.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn main()
{
	p = new P
	s = p.getName()
	for i = 0; i < 2; i += 1
	{
		if s == "a"
		{
			p.advance()
			break
		}
	}
	println(s)
}
EOF
expect_fail "break_used_after_loop" "$WORK/neg_break_used_after_loop.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_continue_loop_carried.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn main()
{
	p = new P
	s = p.getName()
	for i = 0; i < 2; i += 1
	{
		if s == "a"
		{
			p.advance()
			continue
		}
		println(s)
	}
}
EOF
expect_fail "continue_loop_carried" "$WORK/neg_continue_loop_carried.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_multi_return_borrow_mutate.meh" <<'EOF'
@mod main
class Scope
{
	entries:map[string]string
	fn init() { self.entries = new(map[string]string) }
	fn set(k:string, v:string) { self.entries[k] = v }
	fn lookup(k:borrow string) borrow(self) string, bool
	{
		v, ok = self.entries[k]
		if ok { ret v, true }
		ret "", false
	}
}
fn main()
{
	sc = new Scope
	sc.set("a", "1")
	v, ok = sc.lookup("a")
	sc.set("a", "2")
	if ok { println(v) }
}
EOF
expect_fail "multi_return_borrow_mutate" "$WORK/neg_multi_return_borrow_mutate.meh" "cannot mutate a value while it is borrowed"

cat > "$WORK/neg_partial_ret_fallthrough.meh" <<'EOF'
@mod main
class P
{
	pos:int64
	name:string
	fn init() { self.pos = 0; self.name = "a" }
	fn getName() borrow(self) string { ret self.name }
	fn advance() { self.pos += 1 }
}
fn check(flag:bool)
{
	p = new P
	s = p.getName()
	if s == "a"
	{
		p.advance()
		if flag { ret }
	}
	println(s)
}
fn main() { check(false) }
EOF
expect_fail "partial_ret_fallthrough" "$WORK/neg_partial_ret_fallthrough.meh" "cannot mutate a value while it is borrowed"

# 4. darwin/x86_64 ARC & Arena (run under Rosetta if available)
"$MEHC" build -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_ok.meh" -o "$WORK/bin_arc_amd64"
"$MEHC" build -T darwin/x86_64 --memory=arena --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_ok.meh" -o "$WORK/bin_arena_amd64"
if arch -x86_64 /usr/bin/true 2>/dev/null; then
	out="$(MEH_LEAK=1 arch -x86_64 "$WORK/bin_arc_amd64" 2>&1)"
	[ "$out" = "OK" ] || { echo "FAIL darwin/x86_64 ARC output: $out" >&2; exit 1; }
	out="$(arch -x86_64 "$WORK/bin_arena_amd64")"
	[ "$out" = "OK" ] || { echo "FAIL darwin/x86_64 Arena output: $out" >&2; exit 1; }
fi

# 5. Coroutine cancellation & non-suspending mapRelease with borrow(self) methods
cat > "$WORK/test_coro_borrow.meh" <<'EOF'
@mod main
@inc os

class TypeNode
{
	name:string

	fn init(name:string)
	{
		self.name = name
	}
}

class CoroParser
{
	toks:[]string
	pos:int64
	seen:map[string]bool
	types:map[string]TypeNode

	fn init()
	{
		self.toks = ["export", "module", "foo"]
		self.pos = 0
		self.seen = new(map[string]bool)
		self.seen["export"] = true
		self.types = new(map[string]TypeNode)
		self.types["foo"] = new TypeNode("foo")
	}

	fn peekText() borrow(self) string
	{
		if self.pos < len(self.toks)
		{
			ret self.toks[self.pos]
		}
		ret ""
	}

	fn peekAtText(offset:int64) borrow(self) string
	{
		idx = self.pos + offset
		if idx >= 0 and idx < len(self.toks)
		{
			ret self.toks[idx]
		}
		ret ""
	}

	fn lookup(name:string) borrow(self) TypeNode, bool
	{
		t, ok = self.types[name]
		if ok
		{
			ret t, true
		}
		ret nil, false
	}

	fn isContextual(kw:string) bool
	{
		ret self.peekText() == kw
	}

	fn parseUnit() bool
	{
		localMap = new(map[string]bool)
		localMap["x"] = true
		if self.peekText() == "export" and self.peekAtText(1) == "module"
		{
			t, ok = self.lookup("foo")
			if ok and t.name == "foo" and localMap["x"]
			{
				ret true
			}
		}
		ret false
	}
}

fn park(ch:chan[int64])
{
	_ = <-ch
}

fn suspendingWorker(ch:chan[int64], out:chan[bool])
{
	p = new CoroParser
	ok1 = p.peekText() == "export"
	ok2 = p.peekAtText(1) == "module"
	s = p.peekAtText(2)
	t, found = p.lookup("foo")
	park(ch)
	ok3 = (s == "foo") and found and (t != nil) and (t.name == "foo")
	ok4 = p.isContextual("export") and p.parseUnit()
	out <- (ok1 and ok2 and ok3 and ok4)
}

fn cancellingWorker(ready:chan[int64], ch:chan[int64])
{
	p = new CoroParser
	s = p.peekAtText(1)
	t, _ = p.lookup("foo")
	ready <- 1
	park(ch)
	if s == "" and t != nil
	{
		eprintln("unreachable")
	}
}

fn main() int64
{
	_, _ = os.Getenv("PATH")
	p = new CoroParser
	if !p.isContextual("export") or !p.parseUnit()
	{
		eprintln("sync failed")
		ret 1
	}
	ch = new(chan[int64], 1)
	out = new(chan[bool], 1)
	h = co suspendingWorker(ch, out)
	ch <- 1
	res = <-out
	wait(h)
	if !res
	{
		eprintln("coro failed")
		ret 2
	}
	ready = new(chan[int64], 1)
	block = new(chan[int64])
	h2 = co cancellingWorker(ready, block)
	_ = <-ready
	cancel(h2)
	wait(h2)
	println("OK")
	ret 0
}
EOF
"$MEHC" build --stdlib "$STDLIB" "$WORK/test_coro_borrow.meh" -o "$WORK/bin_coro_borrow_host"
out="$(MEH_LEAK=1 "$WORK/bin_coro_borrow_host" 2>&1)"
[ "$out" = "OK" ] || { echo "FAIL host coro borrow output: $out" >&2; exit 1; }
"$MEHC" build -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_coro_borrow.meh" -o "$WORK/bin_coro_borrow_amd64"
if arch -x86_64 /usr/bin/true 2>/dev/null; then
	out="$(MEH_LEAK=1 arch -x86_64 "$WORK/bin_coro_borrow_amd64" 2>&1)"
	[ "$out" = "OK" ] || { echo "FAIL darwin/x86_64 coro borrow output: $out" >&2; exit 1; }
fi

# 6. windows/x86_64 compile check
"$MEHC" build -T windows/x86_64 --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_ok.meh" -o "$WORK/bin_win_amd64.exe"
[ -s "$WORK/bin_win_amd64.exe" ] || { echo "FAIL windows/x86_64 binary missing" >&2; exit 1; }
"$MEHC" build -T windows/x86_64 --static-runtime --static-stdlib --stdlib "$STDLIB" "$WORK/test_coro_borrow.meh" -o "$WORK/bin_win_coro_amd64.exe"
[ -s "$WORK/bin_win_coro_amd64.exe" ] || { echo "FAIL windows/x86_64 coro borrow binary missing" >&2; exit 1; }

echo "PASS: borrow_getter_view_test.sh"
