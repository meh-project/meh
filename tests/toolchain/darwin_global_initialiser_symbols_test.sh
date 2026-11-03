#!/usr/bin/env bash
set -euo pipefail
compiler=${1:?fresh compiler path required}
stdlib=${2:?standard library path required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-global-init-symbols.XXXXXX)
cleanup() {
	result=$?
	if (( result == 0 )); then rm -rf "$tmp"; else printf 'Global-initialiser symbol artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
fail() { printf 'global initialisers: %s\n' "$*" >&2; exit 1; }
cat > "$tmp/main.meh" <<'MEH'
@mod initscope
struct State { value:int64 }
mut Seed:State = new State{value:7}
fn __meh_record_globals_init() int64 { ret 17 }
fn main() int64
{
	if Seed.value != 7 or __meh_record_globals_init() != 17 { ret 1 }
	Seed = new State
	ret 0
}
MEH
export MEH_CACHE_DIR="$tmp/cache"
# Inspect the relocatable object before any linker can discard a duplicate.
MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib --strip always --emit-asm --force -o "$tmp/main.o" > "$tmp/object.log" 2>&1 || { cat "$tmp/object.log" >&2; exit 1; }
/usr/bin/nm -m "$tmp/main.o" > "$tmp/symbols"
awk '
	$NF == "___meh_record_globals_init_" { found=1; if ($0 !~ /non-external/) bad=1 }
	END { exit !found || bad }
' "$tmp/symbols" || fail 'generated initializer is not local'
awk '
	$NF == "___meh_record_globals_init" { found=1; if ($0 ~ /non-external/ || $0 !~ /external/) bad=1 }
	END { exit !found || bad }
' "$tmp/symbols" || fail 'user function sharing the helper name lost its binding'
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/main.o.s" -o "$tmp/assembled.o"
/usr/bin/nm -m "$tmp/assembled.o" > "$tmp/assembled.symbols"
for name in ___meh_record_globals_init ___meh_record_globals_init_; do
	awk -v name="$name" '$NF == name { print $(NF - 1), $NF }' "$tmp/symbols" > "$tmp/expected"
	awk -v name="$name" '$NF == name { print $(NF - 1), $NF }' "$tmp/assembled.symbols" > "$tmp/actual"
	cmp "$tmp/expected" "$tmp/actual"
done
# The explicit LLVM path must keep the generated helper private too.
"$compiler" emit-ir "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
	-O none --force -o "$tmp/program.ll" > "$tmp/ir.log" 2>&1 || { cat "$tmp/ir.log" >&2; exit 1; }
awk '
	/^define / && /__meh_record_globals_init_\(/ { found=1; if ($2 != "internal") bad=1 }
	END { exit !found || bad }
' "$tmp/program.ll" || fail 'LLVM initializer is not internal'
for backend in '' llvm; do
	name=${backend:-direct}
	MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/$name-cache" "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib \
		--strip always --force -o "$tmp/$name" > "$tmp/$name.build.log" 2>&1 || { cat "$tmp/$name.build.log" >&2; exit 1; }
	"$tmp/$name"
done
# The runtime archive contains its own generated initializer; that symbol must
# be local even though ordinary runtime entry points remain external.
archive=$(find "$tmp/direct-cache/runtime-static" -name libmeh_runtime.a -type f | head -n 1)
[ -n "$archive" ] || fail 'missing static runtime archive'
/usr/bin/nm -m "$archive" > "$tmp/runtime.symbols"
awk '
	$NF == "___meh_record_globals_init" { found=1; if ($0 !~ /non-external/) bad=1 }
	END { exit !found || bad }
' "$tmp/runtime.symbols" || fail 'runtime initializer is not local'
# Exercise the archive selection which rejected the compiler build. Runtime
# TLS placement remains a separate image-writing gate.
cat > "$tmp/selection.meh" <<'MEH'
@inc ar
@inc macholink
@inc os
fn main()
{
	data, e = os.ReadfileBytes(os.Envstr("MEH_INIT_OBJECT", "")); if e != nil { eprintln(e.str()); exit(1) }
	unit, e = macholink.DecodeUnit("main.o", data); if e != nil { eprintln(e.str()); exit(1) }
	data, e = os.ReadfileBytes(os.Envstr("MEH_INIT_ARCHIVE", "")); if e != nil { eprintln(e.str()); exit(1) }
	archive, e = ar.Parse(data); if e != nil { eprintln(e.str()); exit(1) }
	library = new macholink.ArchiveInput("runtime.a", archive)
	selected, e = macholink.SelectInputs([macholink.ObjectInput(unit), macholink.LibraryInput(library)], ["_main"])
	if e != nil { eprintln(e.str()); exit(1) }
	if len(selected.units) < 2 { eprintln("runtime archive was not selected"); exit(1) }
}
MEH
MEH_BACKEND= MEH_CACHE_DIR="$tmp/direct-cache" "$compiler" build "$tmp/selection.meh" --stdlib "$stdlib" \
	--runtime full --static-runtime --static-stdlib --strip always --force -o "$tmp/selection" > "$tmp/selection.build.log" 2>&1 || { cat "$tmp/selection.build.log" >&2; exit 1; }
MEH_INIT_OBJECT="$tmp/main.o" MEH_INIT_ARCHIVE="$archive" "$tmp/selection"
printf 'Global-initialiser symbols: local helpers, unchanged user binding, assembly, LLVM and static archive selection passed\n'
