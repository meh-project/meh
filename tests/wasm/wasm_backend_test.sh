#!/bin/sh
set -eu

MEHC="${1:-/tmp/meh-build/mehc-wasm}"
STDLIB="${2:-./stdlib}"
TMP="${TMPDIR:-/tmp/meh-build}/wasm-backend-test"
rm -rf "$TMP"
mkdir -p "$TMP"

if ! command -v node >/dev/null 2>&1; then
	echo "SKIP: node not installed"
	exit 0
fi

# 1. WASI Command test: full language feature suite.
cat << 'EOF' > "$TMP/cmd_test.meh"
@mod main
@inc math
@inc strings

class Point
{
	x:float64
	y:float64

	fn init(x:float64, y:float64)
	{
		self.x = x
		self.y = y
	}

	fn Dist() float64
	{
		ret math.Sqrt((self.x * self.x) + (self.y * self.y))
	}
}

fn Add(a:int64, b:int64) int64
{
	ret a + b
}

fn divmod(a:int64, b:int64) int64, int64
{
	ret a / b, a % b
}

fn testDefer() string
{
	out = "A"
	defer
	{
		println("defer=" + out)
	}
	out = out + "B"
	ret out
}

fn classify(n:int64) string
{
	match n
	{
		case 0: ret "zero"
		case 1, 2: ret "small"
		default: ret "big"
	}
	ret "?"
}

fn main()
{
	q, r = divmod(17, 5)
	println("divmod=" + q.str() + "," + r.str())

	p = new Point(3.0, 4.0)
	println("dist=" + p.Dist().str())

	f, ok = parseFloat("3.14159")
	println("parseFloat=" + f.str() + "," + ok.str())

	sum:int64 = 0
	for i = 0; i < 10; i += 1
	{
		if (i % 2) == 0
		{
			continue
		}
		if i > 7
		{
			break
		}
		sum += i
	}
	println("loop=" + sum.str() + "," + classify(0) + "," + classify(2) + "," + classify(9))

	nums = new([]int64)
	append(nums, 10)
	append(nums, 20)
	append(nums, 30)
	total:int64 = 0
	for idx, v = nums
	{
		total += (idx * 100) + v
	}
	println("slice=" + total.str() + "," + len(nums).str())

	trimmed = strings.Trim("  hello wasm  ")
	println("str=" + trimmed + "," + trimmed[6:10])

	m = new(map[string]int64)
	m["alpha"] = 10
	m["beta"] = 20
	v1, ok1 = m["alpha"]
	v2, ok2 = m["gamma"]
	println("map=" + v1.str() + "," + ok1.str() + "," + v2.str() + "," + ok2.str() + "," + len(m).str())

	d = testDefer()
	println("afterDefer=" + d)
}
EOF

"$MEHC" build "$TMP/cmd_test.meh" --target wasi/wasm32 --stdlib "$STDLIB" -F -o "$TMP/cmd_test.wasm"

OUT=$(node --input-type=module -e '
import fs from "node:fs";
import { WASI } from "node:wasi";
const bytes = fs.readFileSync(process.argv[1]);
if (!WebAssembly.validate(bytes)) throw new Error("cmd_test.wasm failed validation");
const wasi = new WASI({ version: "preview1" });
const mod = await WebAssembly.compile(bytes);
const inst = await WebAssembly.instantiate(mod, wasi.getImportObject());
wasi.start(inst);
const sum = inst.exports.Add(19n, 23n);
if (sum !== 42n) throw new Error("Add(19, 23) = " + sum);
' "$TMP/cmd_test.wasm")

EXPECTED="divmod=3,2
dist=5
parseFloat=3.14159,true
loop=16,zero,small,big
slice=360,3
str=hello wasm,wasm
map=10,true,0,false,2
defer=AB
afterDefer=AB"

if [ "$OUT" != "$EXPECTED" ]; then
	echo "FAIL: command output mismatch"
	echo "--- got ---"
	printf "%s\n" "$OUT"
	echo "--- expected ---"
	printf "%s\n" "$EXPECTED"
	exit 1
fi

# 2. WASI Reactor test: no main(), exports _initialize + public Greet(string) string.
cat << 'EOF' > "$TMP/reactor_test.meh"
@mod main
@inc strings

mut callCount:int64 = 0

fn Greet(name:string) string
{
	callCount += 1
	ret "Hello, " + strings.Trim(name) + " (#" + callCount.str() + ")!"
}
EOF

"$MEHC" build "$TMP/reactor_test.meh" --target wasi/wasm32 --stdlib "$STDLIB" -F -o "$TMP/reactor_test.wasm"

node --input-type=module -e '
import fs from "node:fs";
import { WASI } from "node:wasi";
const bytes = fs.readFileSync(process.argv[1]);
if (!WebAssembly.validate(bytes)) throw new Error("reactor_test.wasm failed validation");
const wasi = new WASI({ version: "preview1" });
const mod = await WebAssembly.compile(bytes);
const inst = await WebAssembly.instantiate(mod, wasi.getImportObject());
wasi.initialize(inst);
const ex = inst.exports;
const enc = new TextEncoder();
const dec = new TextDecoder();

function callStr(fnName, input) {
	const raw = enc.encode(input);
	const buf = ex.meh_alloc(raw.length || 1);
	new Uint8Array(ex.memory.buffer, buf, raw.length).set(raw);
	const arg = ex.meh_str_new(buf, raw.length);
	ex.meh_free(buf);
	const res = ex[fnName](arg);
	ex.meh_str_release(arg);
	const ptr = ex.meh_str_ptr(res);
	const len = ex.meh_str_len(res);
	const out = dec.decode(new Uint8Array(ex.memory.buffer, ptr, len));
	ex.meh_str_release(res);
	return out;
}

const g1 = callStr("Greet", "  WASM  ");
const g2 = callStr("Greet", "Meh");
if (g1 !== "Hello, WASM (#1)!") throw new Error("unexpected g1: " + g1);
if (g2 !== "Hello, Meh (#2)!") throw new Error("unexpected g2: " + g2);
' "$TMP/reactor_test.wasm"

rm -rf "$TMP"
echo "PASS: wasm_backend_test.sh (command + reactor)"
