#!/bin/sh
set -eu
compiler=${1:?fresh compiler required}
stdlib=${2:?standard library required}
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-native-source-cache.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$work"; else printf 'Native source cache artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$work/cache"
runtime=none

fail() { printf '%s: %s\n' "$target" "$*" >&2; exit 1; }

case "$(uname -s)/$(uname -m)" in
	Darwin/arm64|Darwin/aarch64) host=darwin/arm64 ;;
	Darwin/x86_64) host=darwin/amd64 ;;
	Linux/aarch64|Linux/arm64) host=linux/arm64 ;;
	Linux/x86_64) host=linux/amd64 ;;
	*) host= ;;
esac

build() (
	record=$1
	shift
	"$producer" build "$dir/src" -T "$target" --stdlib "$stdlib" --runtime "$runtime" -o "$out" --record "$dir/$record.json" "$@" > "$dir/$record.log" 2>&1 ||
		{ cat "$dir/$record.log" >&2; fail "build $record failed"; }
)

write_leaf() {
	leaf="$dir/src/a-change.meh"
	if [ -f "$leaf" ]; then touch -r "$leaf" "$dir/source-timestamp"; fi
	if [ "$1" = 1 ]; then
		printf '@mod sample\nfn changedLeaf(n:int64) int64 { ret n + 1 }\n'
	else
		printf '@mod sample\nfn changedLeaf(n:int64) int64 { if n < 0 { ret %d - n }; ret n + %d }\n' "$1" "$1"
	fi > "$leaf"
	if [ -e "$dir/source-timestamp" ]; then touch -r "$dir/source-timestamp" "$leaf"; fi
}

check_noop() {
	record=$1
	shift
	ln "$out" "$dir/$record.before"
	touch -r "$out" "$dir/$record.timestamp"
	build "$record" "$@"
	jq -e --arg out "$out" '
		any(.events[]; .kind == "reuse" and .to == $out) and
		all(.events[]; .kind != "compile" or .to != $out)
	' "$dir/$record.json" >/dev/null || fail "$record did not reuse the target"
	if [ ! "$out" -ef "$dir/$record.before" ] || [ "$out" -nt "$dir/$record.timestamp" ] ||
		[ "$dir/$record.timestamp" -nt "$out" ]; then fail "$record replaced or rewrote the target"; fi
}

check_reuse() {
	jq -e --arg symbol "$1" --arg file "/$2" '
		any(.events[]; .kind == "reuse-native-function" and (.to | test("(^|[._])" + $symbol + "$")) and (.from | endswith($file)))
	' "$dir/$3.json" >/dev/null || fail "$3 lowered $1 in $2 again"
}

check_edit() {
	record=$1
	value=$2
	changed=$3
	bias=$4
	shift 4
	build "$record" "$@"
	for symbol in Preserved Classify; do check_reuse "$symbol" keep.meh "$record"; done
	check_reuse Branch branch.meh "$record"
	jq -e --arg out "$out" --arg changed "/$changed" '
		all(.events[]; .kind != "reuse" or .to != $out) and
		any(.events[]; .kind == "reuse-parse" and (.from | endswith("/keep.meh"))) and
		any(.events[]; .kind == "reuse-checked-body" and (.from | endswith("/keep.meh")) and .to == "Classify") and
		all(.events[]; (.from | endswith($changed) | not) or
			(.kind != "reuse-native-function" and .kind != "reuse-machine-code" and
			 .kind != "reuse-parse" and .kind != "reuse-checked-body"))
	' "$dir/$record.json" >/dev/null || fail "$record reused the edited source or missed the unchanged parse"
	if [ "$target" = "$host" ]; then
		"${CC:-cc}" -I"$dir" "$work/driver.c" "$out" -o "$dir/driver"
		"$dir/driver" "$value" "$bias" || fail "$record returned the wrong value"
	fi
	cp "$out" "$dir/$record.incremental"
	build "$record-clean" "$@" --force
	cmp "$dir/$record.incremental" "$out" || fail "$record differs from a clean build"
}

cat > "$work/driver.c" <<'C'
#include "sample.h"
#include <stdlib.h>

int main(int argc, char **argv)
{
	if (argc != 3)
		return 1;
#ifdef sample_GlobalValue
	if (sample_GlobalValue() != atoi(argv[2]) || sample_Fold(5) != 10)
		return 1;
#endif
	return sample_Caller(4) != atoi(argv[1]) + 4 ||
		sample_Caller(-2) != atoi(argv[1]) + 2 ||
		sample_Branch(-4) != -10 || sample_Branch(7) != 41 || sample_Branch(6) != 1 ||
		sample_Classify(-1) != 1 || sample_Classify(0) != 2 ||
		sample_Classify(103) != 3 || sample_Classify(4) != 8;
}
C

for target in darwin/arm64 darwin/amd64 linux/arm64 linux/amd64 freebsd/arm64 freebsd/amd64 netbsd/arm64 netbsd/amd64 windows/amd64; do
	dir="$work/${target%/*}-${target#*/}"
	mkdir -p "$dir/src"
	cat > "$dir/src/keep.meh" <<'MEH'
@mod sample
fn Preserved(n:int64) int64 { ret n * 3 + 2 }
fn Classify(n:int64) int64
{
	if n < 0 { ret 1 }
	if n == 0 { ret 2 } else { if n > 100 { ret 3 } }
	ret n + 4
}
MEH
	cat > "$dir/src/branch.meh" <<'MEH'
@mod sample
fn Branch(n:int64) int64
{
	if n < 0 { ret Preserved(n) }
	if n == 7 { ret 41 }
	ret n - 5
}
fn Caller(n:int64) int64 { ret changedLeaf(n) }
MEH
	set -- --static
	out="$dir/libsample.a"
	if [ "$target" = windows/amd64 ]; then set --; out="$dir/sample.lib"; fi
	producer=$compiler
	write_leaf 1
	build initial "$@"
	check_noop unchanged "$@"
	write_leaf 2
	check_edit edited 2 a-change.meh 0 "$@"
	if cmp -s "$dir/unchanged.before" "$out"; then fail "source edit produced an unchanged library"; fi

	if [ "$host" = darwin/arm64 ] && [ "$target" = "$host" ]; then
		cp "$compiler" "$work/compatible"
		for lib in "$(dirname -- "$compiler")"/libmeh_*.dylib; do
			if [ -f "$lib" ]; then cp "$lib" "$work/"; fi
		done
		/usr/bin/codesign --force --sign - --identifier test.cache.source.compatible "$work/compatible" >/dev/null 2>&1
		if cmp -s "$compiler" "$work/compatible"; then fail "test compiler identities match"; fi
		set -- "$@" --cache-compiler-epoch test-native-source
		build epoch "$@"
		producer="$work/compatible"
		check_noop replacement "$@"
		write_leaf 3
		check_edit replacement-edit 3 a-change.meh 0 "$@"
	fi

	printf '@mod sample\nmut bias:int64 = 11\n' > "$dir/src/global.meh"
	cat > "$dir/src/state.meh" <<'MEH'
@mod sample
fn GlobalValue() int64 { ret bias }
fn Fold(n:int64) int64
{
	total:int64 = 0
	for i = 0; i < n; i += 1 { total += i }
	ret total
}
MEH
	if [ "$target" = windows/amd64 ]; then
		printf 'struct Pair { left:int64; right:int64 }\nfn Pick(p:Pair) int64 { ret p.right }\n' >> "$dir/src/state.meh"
	fi
	build with-state "$@"
	write_leaf 4
	check_edit state-edit 4 a-change.meh 11 "$@"
	check_reuse GlobalValue state.meh state-edit
	check_reuse Fold state.meh state-edit
	if [ "$target" = windows/amd64 ]; then check_reuse Pick state.meh state-edit; fi
	printf '@mod sample\nmut bias:int8 = -12\n' > "$dir/src/global.meh"
	check_edit global-width 4 global.meh -12 "$@"
	check_reuse Fold state.meh global-width
	if [ "$target" = darwin/arm64 ]; then
		printf '@mod sample\nfn changedLeaf(n:int64) bool { ret n == 4 }\n' > "$dir/src/a-change.meh"
		if "$producer" build "$dir/src" -T "$target" --stdlib "$stdlib" --runtime none -o "$out" "$@" > "$dir/type-error.log" 2>&1; then
			fail 'caller accepted changed bool return type'
		fi
		grep -E 'error:.*(int64|bool)' "$dir/type-error.log" >/dev/null || fail 'missing return type diagnostic'
		cmp "$dir/global-width.incremental" "$out" || fail 'type error replaced the last valid output'
	fi
	printf 'Passed native source reuse, no-op and clean comparison for %s\n' "$target"
done

(
target=linux/amd64
dir="$work/managed"
out="$dir/managed.o"
producer=$compiler
runtime=full
mkdir -p "$dir/src"
cat > "$dir/src/managed.meh" <<'MEH'
@mod sample
fn Width(s:borrow[string]) int64 { ret len(s) }
fn OwnedWidth(s:string) int64 { ret len(s) }
fn Word() string { ret "unchanged" }
fn Bound(values:borrow[[]int64]) int64 { ret len(values) }
fn Read(box:borrow[Box]) int64 { ret box.value }
fn Divide(n:int64, count:int64) int64 { ret n / count }
fn Paired(a:borrow[Box], b:borrow[Box]) int64 { ret a.value + b.value }
MEH
printf '@mod sample\nclass Box { value:int64 }\n' > "$dir/src/layout.meh"
printf '@mod sample\nfn Changed(n:int64, count:int64) int64 { ret n / count }\n' > "$dir/src/a-change.meh"
export MEH_BACKEND_OBJECT_ONLY=1
build managed
printf '@mod sample\nfn Changed(n:int64, count:int64) int64 { ret n + count }\n' > "$dir/src/a-change.meh"
build managed-edit
for symbol in Width OwnedWidth Word Bound Read Divide Paired; do check_reuse "$symbol" managed.meh managed-edit; done
jq -e '[.events[] | select(.kind == "reuse-checked-body" and (.from | endswith("/managed.meh"))) | .to] |
	contains(["Width", "OwnedWidth", "Word", "Bound", "Read", "Paired"])' "$dir/managed-edit.json" >/dev/null ||
	fail 'unchanged managed bodies were checked again'
cp "$out" "$dir/incremental"
build managed-clean --force
cmp "$out" "$dir/incremental" || fail 'managed object differs from a clean build'
printf '@mod sample\nclass Box { prefix:int64; value:int64 }\n' > "$dir/src/layout.meh"
build managed-layout
check_reuse Divide managed.meh managed-layout
jq -e 'all(.events[]; (.kind != "reuse-native-function" and .kind != "reuse-checked-body") or (.to | test("(^|[._])(Read|Paired)$") | not))' \
	"$dir/managed-layout.json" >/dev/null || fail 'class field readers reused an obsolete layout'
cp "$out" "$dir/layout-incremental"
build managed-layout-clean --force
cmp "$out" "$dir/layout-incremental" || fail 'class field layout differs from a clean build'
printf '@mod sample\nclass Box { prefix:int64; renamed:int64 }\n' > "$dir/src/layout.meh"
if build managed-missing-field > "$dir/expected-diagnostic" 2>&1; then fail 'field removal reused a stale checked body'; fi
grep -Fq "has no member 'value'" "$dir/managed-missing-field.log" || fail 'missing class field diagnostic'
printf 'Passed managed object reuse for %s\n' "$target"
)

(
target=linux/amd64
dir="$work/semantic"
out="$dir/semantic.o"
producer=$compiler
runtime=full
mkdir -p "$dir/src"
cat > "$dir/src/types.meh" <<'MEH'
@mod sample
class Box
{
	value:int64
	fn Get() int64 { ret self.value }
	fn BorrowSelf() borrow(self) Box { ret self }
	fn Combined(extra:int64) int64 { ret self.Get() + extra }
}
fn identity[T](v:T) T { ret v }
fn consumeText(s:take[string]) int64 { ret len(s) }
MEH
cat > "$dir/src/keep.meh" <<'MEH'
@mod sample
fn UseMethod(b:borrow[Box]) int64 { ret b.Combined(5) }
fn UseGenericExplicit(x:int64) int64 { ret identity[int64](x) }
fn UseGenericInferred(x:int64) int64 { ret identity(x) }
fn UseBorrow(b:borrow[Box]) int64
{
	same = b.BorrowSelf()
	ret same.value
}
fn UseTransfer(s:string) int64 { ret consumeText(s) }
MEH
printf '@mod sample\nfn Changed(n:int64) int64 { ret n + 1 }\n' > "$dir/src/a-change.meh"
export MEH_BACKEND_OBJECT_ONLY=1
build semantic
printf '@mod sample\nfn Changed(n:int64) int64 { ret n + 2 }\n' > "$dir/src/a-change.meh"
build semantic-edit
jq -e '[.events[] | select(.kind == "reuse-checked-body" and (.from | endswith("/keep.meh"))) | .to] |
	contains(["UseMethod", "UseGenericExplicit", "UseGenericInferred", "UseBorrow", "UseTransfer"])' "$dir/semantic-edit.json" >/dev/null ||
	fail 'method, generic, borrow or transfer bodies were checked again'
jq -e '[.events[] | select(.kind == "reuse-checked-body" and (.from | endswith("/types.meh"))) | .to] |
	contains(["Get", "BorrowSelf", "Combined", "consumeText", "identity$int64"])' "$dir/semantic-edit.json" >/dev/null ||
	fail 'method receiver or generic instance bodies were checked again'
cp "$out" "$dir/incremental"
build semantic-clean --force
cmp "$out" "$dir/incremental" || fail 'semantic object differs from a clean build'
printf 'Passed semantic cache reuse for methods, generics, borrows and transfers on %s\n' "$target"
)

(
target=linux/amd64
dir="$work/amd64-effects"
out="$dir/effects.o"
producer=$compiler
runtime=full
mkdir -p "$dir/src"
cat > "$dir/src/effects.meh" <<'MEH'
@mod sample
interface Adder
{
	fn Add(n:int64) int64
}
class Counter
{
	base:int64
	fn init(base:int64) { self.base = base }
	fn Add(n:int64) int64 { ret self.base + n }
}
fn doubleIt(v:int64) int64 { ret v * 2 }
fn applyFn(f:fn(int64) int64, x:int64) int64 { ret f(x) }
fn UseCapture(bias:int64, x:int64) int64
{
	add = fn(v:int64) int64 { ret v + bias }
	ret applyFn(add, x)
}
fn CallIndirect(x:int64) int64 { ret applyFn(doubleIt, x) }
fn UseInterface(n:int64) int64
{
	item:Adder = new Counter(10)
	ret item.Add(n)
}
MEH
printf '@mod sample\nfn Changed(n:int64) int64 { ret n + 1 }\n' > "$dir/src/a-change.meh"
export MEH_BACKEND_OBJECT_ONLY=1
build effects
printf '@mod sample\nfn Changed(n:int64) int64 { ret n + 2 }\n' > "$dir/src/a-change.meh"
build effects-edit
for symbol in UseCapture CallIndirect UseInterface applyFn doubleIt; do
	check_reuse "$symbol" effects.meh effects-edit
done
cp "$out" "$dir/incremental"
build effects-clean --force
cmp "$out" "$dir/incremental" || fail 'amd64 effects object differs from a clean build'
printf 'Passed AMD64 capture, indirect-call and interface reuse for %s\n' "$target"
)

(
target=linux/amd64
dir="$work/amd64-coro"
out="$dir/coro.o"
producer=$compiler
runtime=full
mkdir -p "$dir/src"
cat > "$dir/src/coro.meh" <<'MEH'
@mod sample
class Box { value:int64 }
fn taskWorker(n:int64)
{
	s = "work"
	_ = len(s) + n
}
fn SpawnTask(n:int64) int64
{
	b = new Box
	b.value = n
	co taskWorker(n)
	ret b.value
}
MEH
printf '@mod sample\nfn Changed(n:int64) int64 { ret n + 1 }\n' > "$dir/src/a-change.meh"
export MEH_BACKEND_OBJECT_ONLY=1
build coro
printf '@mod sample\nfn Changed(n:int64) int64 { ret n + 2 }\n' > "$dir/src/a-change.meh"
build coro-edit
for symbol in SpawnTask taskWorker; do
	check_reuse "$symbol" coro.meh coro-edit
done
cp "$out" "$dir/incremental"
build coro-clean --force
cmp "$out" "$dir/incremental" || fail 'amd64 coroutine object differs from a clean build'
printf 'Passed AMD64 coroutine and cancellation cleanup reuse for %s\n' "$target"
)

# Debug executables contain an N_OSO entry naming the temporary object.
# Compare each section and verify the dSYM belongs to the linked executable.
debug_sections() {
	symbols="$out.dSYM/Contents/Resources/DWARF/program"
	[ "$(dwarfdump --uuid "$out" | awk '{print $2}')" = "$(dwarfdump --uuid "$symbols" | awk '{print $2}')" ] ||
		fail 'dSYM UUID mismatch'
	dwarfdump --verify "$symbols" >/dev/null || fail 'invalid DWARF'
	for image in "$out" "$symbols"; do
		otool -l "$image" > "$dir/load-commands" || fail 'could not read Mach-O load commands'
		awk '$1 == "sectname" { section = $2 } $1 == "segname" && section { print $2, section; section = "" }' \
			"$dir/load-commands" > "$dir/sections"
		[ -s "$dir/sections" ] || fail 'Mach-O has no sections'
		while read -r segment section; do otool -s "$segment" "$section" "$image"; done < "$dir/sections"
	done
}

repair_debug() (
	record=$1
	changed=$2
	shift 2
	cp "$changed" "$dir/$record.before"
	if ! build "$record" "$@" 2>/dev/null; then
		grep -Eq 'already exists|--force' "$dir/$record.log" || fail "$record failed without an ownership diagnostic"
		cmp "$changed" "$dir/$record.before" || fail "$record changed an unowned output"
		build "$record-forced" "$@" --force
	fi
	debug_sections >/dev/null
)

for target in linux/amd64 linux/arm64 darwin/arm64; do
	if [ "$target" = darwin/arm64 ] && [ "$target" != "$host" ]; then continue; fi
	dir="$work/exe-${target%/*}-${target#*/}"
	mkdir -p "$dir/src"
	producer=$compiler
	out="$dir/program"
	set --
	runtime=none
	if [ "$target" = darwin/arm64 ]; then
		libraries=${MEH_NATIVE_LIBRARY_DIR:-$(dirname -- "$stdlib")/build/darwin-arm64/auto}
		if [ -f "$libraries/libmeh_runtime.dylib" ] && [ -f "$libraries/libmeh_std.dylib" ]; then
			export LIBRARY_PATH="$libraries${LIBRARY_PATH:+:$LIBRARY_PATH}"
			runtime=auto
		else
			runtime=full
		fi
		set -- --debug-info --strip never
	fi
	printf '@mod main\nfn score(n:int64) int64 { if n == 9 { ret 43 }; ret n + 10 }\n' > "$dir/src/keep.meh"
	printf '@mod main\nfn main() int64 { ret score(3) + changed(4) }\n' > "$dir/src/main.meh"
	printf '@mod main\nfn changed(n:int64) int64 { ret n + 1 }\n' > "$dir/src/a-change.meh"
	build typed "$@"
	if [ "$target" = darwin/arm64 ]; then
		debug="$out.dSYM/Contents/Resources/DWARF/program"
		ln "$debug" "$dir/dwarf-before"
		touch -r "$debug" "$dir/dwarf-timestamp"
	fi
	check_noop exe-noop "$@"
	if [ "$target" = darwin/arm64 ]; then
		if [ ! "$debug" -ef "$dir/dwarf-before" ] || [ "$debug" -nt "$dir/dwarf-timestamp" ] ||
			[ "$dir/dwarf-timestamp" -nt "$debug" ]; then fail 'unchanged build rewrote DWARF'; fi
		mv "$out.dSYM" "$dir/saved.dSYM"
		build missing-debug "$@"
		debug_sections >/dev/null
	fi
	printf '@mod main\nfn changed(n:int64) int64 { if n < 0 { ret 0 }; ret n + 2 }\n' > "$dir/src/a-change.meh"
	build typed-edit "$@"
	if [ "${target#*/}" = arm64 ]; then
		jq -e 'any(.events[]; .kind == "reuse-native-function" and .detail == "arm64-scalar" and (.to | endswith("score")))' \
			"$dir/typed-edit.json" >/dev/null || fail 'typed emitter lowered score again'
	fi
	if [ "$target" = "$host" ]; then
		result=0
		"$out" || result=$?
		[ "$result" = 19 ] || fail "incremental executable returned $result"
	fi
	if [ "$target" = darwin/arm64 ]; then
		mv "$out.dSYM" "$dir/edited.dSYM"
		mv "$dir/saved.dSYM" "$out.dSYM"
		repair_debug stale-debug "$debug" "$@"
		plist="$out.dSYM/Contents/Info.plist"
		printf 'changed property list\n' > "$plist"
		repair_debug changed-plist "$plist" "$@"
		/usr/libexec/PlistBuddy -c 'Print :CFBundlePackageType' "$plist" | grep -Fxq dSYM ||
			fail 'did not repair the dSYM property list'
		cp "$dir/exe-noop.before" "$out"
		repair_debug stale-image "$out" "$@"
		result=0
		"$out" || result=$?
		[ "$result" = 19 ] || fail 'stale executable was reused'
	fi
	if [ "$target" = darwin/arm64 ]; then debug_sections > "$dir/incremental"; else cp "$out" "$dir/incremental"; fi
	build typed-clean "$@" --force
	if [ "$target" = darwin/arm64 ]; then
		debug_sections > "$dir/clean"
		cmp "$dir/incremental" "$dir/clean" || fail 'debug executable sections differ from a clean build'
	else
		cmp "$dir/incremental" "$out" || fail 'executable differs from a clean build'
	fi
	printf 'Passed executable reuse for %s\n' "$target"
done
