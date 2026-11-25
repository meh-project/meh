#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=$1
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-global-defaults.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_BACKEND="${MEH_BACKEND-llvm}"
export MEH_CACHE_DIR="$tmp/cache"
if command -v gtimeout >/dev/null 2>&1; then bound=gtimeout; else bound=timeout; fi

build()
{
	if ! "$bound" -k 5 120 "$compiler" build "$@" --stdlib "$root/stdlib" --force >"$tmp/build.log" 2>&1; then
		cat "$tmp/build.log" >&2
		exit 1
	fi
}

mkdir -p "$tmp/defaults"
cat >"$tmp/defaults/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("defaults")
	lib = p.SharedLibrary("defaults")
	lib.Source("defaults.meh")
	mehk.AddProject(p)
}
EOF
cat >"$tmp/defaults/defaults.meh" <<'EOF'
@mod defaults
struct Leaf { code:int64; label:string }
struct Outer { leaf:Leaf }
mut Value:Outer
mut Other:Outer
mut Words:[]string = ["library", "list"]
mut Fractions:[]float64 = [1.25, -2.5]
mut Records:[]Outer = [new Outer{leaf:new Leaf{code:11, label:"list record"}}]
mut Initial:Outer = new Outer{leaf:new Leaf{code:7, label:"initial"}}
fn CheckDefaults() int64
{
	if len(Words) != 2 or Words[1] != "list" { ret 5 }
	if Fractions[0] != 1.25 or Fractions[1] != -2.5 { ret 6 }
	if len(Records) != 1 or Records[0].leaf.code != 11 or Records[0].leaf.label != "list record" { ret 7 }
	if Initial.leaf.code != 7 or Initial.leaf.label != "initial" { ret 4 }
	if Value.leaf.code != 0 or Value.leaf.label != "" { ret 1 }
	Value.leaf.code = 7
	Other = Value
	Value.leaf.code = 9
	if Other.leaf.code != 7 { ret 2 }
	Value = new Outer
	if Value.leaf.code != 0 or Value.leaf.label != "" { ret 3 }
	ret 0
}
EOF
build "$tmp/defaults" --shared-runtime external --runtime full
case "$(uname -s)" in Darwin) library=libdefaults.dylib ;; *) library=libdefaults.so ;; esac
cat >"$tmp/consumer.meh" <<EOF
@dynlib "defaults/$library"
extern fn CheckDefaults() int64
fn main()
{
	if CheckDefaults() != 0 { exit(1) }
	println("library struct globals ok")
}
EOF
build "$tmp/consumer.meh" --runtime full -o "$tmp/consumer"
"$bound" -k 2 10 "$tmp/consumer" >"$tmp/stdout" 2>"$tmp/stderr"
printf 'library struct globals ok\n' >"$tmp/expected"
cmp "$tmp/expected" "$tmp/stdout"
test ! -s "$tmp/stderr"
echo "struct_global_defaults_test: ok"
