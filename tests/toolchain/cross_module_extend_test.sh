#!/bin/sh
set -eu
compiler=${1:?usage: cross_module_extend_test.sh COMPILER STDLIB}
stdlib=${2:?usage: cross_module_extend_test.sh COMPILER STDLIB}

tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-cross-extend.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

export XDG_CACHE_HOME="$tmp/cache"
export MEH_CACHE_DIR="$tmp/cache"
export TMPDIR="$tmp"

# 1. Extend stdlib class (term/linedit Editor) + interface conformance
cat >"$tmp/stdlib_extend.meh" <<'EOF'
@mod main
@inc term/linedit

interface Describer
{
	fn describe() string
}

extend class linedit.Editor
{
	fn setWrapped(prefix:string, body:string)
	{
		self.replace(prefix + ":" + body)
	}

	fn describe() string
	{
		ret self.value() + "@" + self.position().str()
	}
}

fn show(d:Describer) string
{
	ret d.describe()
}

fn main()
{
	ed = new linedit.Editor()
	ed.setWrapped("cmd", "hello")
	if ed.describe() != "cmd:hello@9"
	{
		println("FAIL: describe=" + ed.describe())
		exit(1)
	}
	if show(ed) != "cmd:hello@9"
	{
		println("FAIL: iface=" + show(ed))
		exit(1)
	}
	println("OK")
}
EOF

# Static build + run
"$compiler" build "$tmp/stdlib_extend.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/stdlib_extend_static"
out=$("$tmp/stdlib_extend_static")
if [ "$out" != "OK" ]; then
	echo "FAIL: static stdlib extend output: $out" >&2
	exit 1
fi

# Dynamic build + run (tests local emission when extending a shared-provider class)
"$compiler" build "$tmp/stdlib_extend.meh" --stdlib "$stdlib" -o "$tmp/stdlib_extend_dyn"
out=$("$tmp/stdlib_extend_dyn")
if [ "$out" != "OK" ]; then
	echo "FAIL: dynamic stdlib extend output: $out" >&2
	exit 1
fi

# AMD64 cross-compile
"$compiler" build "$tmp/stdlib_extend.meh" -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/stdlib_extend_amd64"

# 2. mehc shape formatting & unused-import lint on cross-module extend
cat >"$tmp/extend_only.meh" <<'EOF'
@mod ext
@inc term/linedit

extend class linedit.Editor
{
	fn length() int64
	{
		ret len(self.value())
	}
}
EOF

shape_fmt=$("$compiler" shape -p "$tmp/extend_only.meh")
if ! printf '%s\n' "$shape_fmt" | grep -q "extend class linedit.Editor"; then
	echo "FAIL: mehc shape -p mangled extend class linedit.Editor: $shape_fmt" >&2
	exit 1
fi
shape_lint=$("$compiler" shape --lint --check --stdlib "$stdlib" "$tmp/extend_only.meh" 2>&1)
if echo "$shape_lint" | grep -qi "unused"; then
	echo "FAIL: mehc shape --lint flagged unused import: $shape_lint" >&2
	exit 1
fi

# 3. User-module extend (non-colliding, colliding class name, and third-module extend)
mkdir -p "$tmp/pkg/ext/helper"

cat >"$tmp/pkg/ext/helper/helper.meh" <<'EOF'
@mod helper

class Widget
{
	label:string
	fn init(label:string)
	{
		self.label = label
	}
	fn tag() string
	{
		ret "helper:" + self.label
	}
}

class Gadget
{
	count:int64
	fn init(count:int64)
	{
		self.count = count
	}
}

class hidden
{
	n:int64
}
EOF

cat >"$tmp/pkg/ext/ext.meh" <<'EOF'
@mod ext
@inc ./helper

extend class helper.Gadget
{
	fn doubled() int64
	{
		ret self.count * 2
	}
}
EOF

cat >"$tmp/pkg/main.meh" <<'EOF'
@mod main
@inc ./ext/helper
@inc ./ext

class Widget
{
	id:int64
	fn init(id:int64)
	{
		self.id = id
	}
}

extend class Widget
{
	fn kind() string
	{
		ret "local:" + self.id.str()
	}
}

extend class helper.Widget
{
	fn shouted() string
	{
		ret self.tag() + "!"
	}
}

fn main()
{
	hw = new helper.Widget("alpha")
	lw = new Widget(7)
	g = new helper.Gadget(21)
	if hw.shouted() != "helper:alpha!"
	{
		println("FAIL: hw.shouted=" + hw.shouted())
		exit(1)
	}
	if lw.kind() != "local:7"
	{
		println("FAIL: lw.kind=" + lw.kind())
		exit(1)
	}
	if g.doubled() != 42
	{
		println("FAIL: g.doubled=" + g.doubled().str())
		exit(1)
	}
	println("OK")
}
EOF

"$compiler" build "$tmp/pkg/main.meh" --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/pkg_app"
out=$("$tmp/pkg_app")
if [ "$out" != "OK" ]; then
	echo "FAIL: pkg app output: $out" >&2
	exit 1
fi

# Also test AMD64 cross-compile for colliding + third-module extend
"$compiler" build "$tmp/pkg/main.meh" -T darwin/x86_64 --static-runtime --static-stdlib --stdlib "$stdlib" -o "$tmp/pkg_app_amd64"

# 4. Reject extending a private class from another module
cat >"$tmp/pkg/reject_private.meh" <<'EOF'
@mod main
@inc ./ext/helper

extend class helper.hidden
{
	fn peek() int64
	{
		ret self.n
	}
}

fn main() {}
EOF
if "$compiler" check "$tmp/pkg/reject_private.meh" --stdlib "$stdlib" >/dev/null 2>&1; then
	echo "FAIL: extending private cross-module class should have failed check" >&2
	exit 1
fi

# 5. Reject unqualified extend of a class from an @inc'd module
cat >"$tmp/pkg/reject_unqualified.meh" <<'EOF'
@mod main
@inc ./ext/helper

extend class Gadget
{
	fn peek() int64
	{
		ret self.count
	}
}

fn main() {}
EOF
if "$compiler" check "$tmp/pkg/reject_unqualified.meh" --stdlib "$stdlib" >/dev/null 2>&1; then
	echo "FAIL: unqualified cross-module extend should have failed check" >&2
	exit 1
fi

# 6. Reject extending a class from an unimported module
cat >"$tmp/pkg/reject_unimported.meh" <<'EOF'
@mod main

extend class helper.Gadget
{
	fn peek() int64
	{
		ret 1
	}
}

fn main() {}
EOF
if "$compiler" check "$tmp/pkg/reject_unimported.meh" --stdlib "$stdlib" >/dev/null 2>&1; then
	echo "FAIL: unimported cross-module extend should have failed check" >&2
	exit 1
fi

echo "PASS: cross_module_extend_test.sh"
