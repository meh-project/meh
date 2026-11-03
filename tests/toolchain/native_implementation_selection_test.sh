#!/bin/sh
set -eu
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: native_implementation_selection_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-native-selection.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Native selection artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
mkdir "$tmp/base"
cat > "$tmp/base/choice.c" <<'C'
#include <stdint.h>
int64_t nativeChoice(void) { return 1; }
C
cat > "$tmp/base/choice.s" <<'ASM'
.text
.p2align 2
.globl _nativeChoice
_nativeChoice:
	mov x0, #2
	ret
.globl _nativeOther
_nativeOther:
	mov x0, #3
	ret
ASM
for fixture in forward reverse fallback imported multi cpp objc objcpp; do
	mkdir "$tmp/$fixture"
	cp "$tmp/base/choice.c" "$tmp/base/choice.s" "$tmp/$fixture/"
	case "$fixture" in
		forward) directives='@impl c nativeChoice "choice.c"
@impl asm darwin/arm64 nativeChoice "choice.s"' ;;
		reverse) directives='@impl asm darwin/aarch64 nativeChoice "choice.s"
@impl c nativeChoice "choice.c"
@impl asm darwin/arm64 nativeChoice "choice.s"' ;;
		fallback) directives='@impl c nativeChoice "choice.c"
@impl asm linux/arm64 nativeChoice "choice.s"' ;;
		imported) directives='@impl c nativeChoice "choice.c"
@impl asm darwin/arm64 nativeChoice "choice.s"' ;;
		multi) directives='@impl c nativeChoice "choice.c"
@impl c nativeOther "other.c"
@impl asm darwin/arm64 nativeChoice "choice.s"
@impl asm darwin/arm64 nativeOther "choice.s"'
			printf '#include <stdint.h>\nint64_t nativeOther(void) { return 1; }\n' > "$tmp/$fixture/other.c" ;;
		*)
			extension=cpp; [ "$fixture" != objc ] || extension=m; [ "$fixture" != objcpp ] || extension=mm
			rm "$tmp/$fixture/choice.c"
			printf '#error matching assembly must suppress this fallback\n' > "$tmp/$fixture/choice.$extension"
			directives="@impl $fixture nativeChoice \"choice.$extension\"
@impl asm darwin/arm64 nativeChoice \"choice.s\"" ;;
	esac
	printf 'extern fn nativeChoice() int64\n%s\n' "$directives" > "$tmp/$fixture/main.meh"
	if [ "$fixture" = multi ]; then
		printf 'extern fn nativeOther() int64\nfn main() { println(nativeChoice() + nativeOther()) }\n' >> "$tmp/$fixture/main.meh"
	elif [ "$fixture" = imported ]; then
		mkdir "$tmp/$fixture/provider"
		mv "$tmp/$fixture/choice.c" "$tmp/$fixture/choice.s" "$tmp/$fixture/provider/"
		{ printf '@mod provider\n'; cat "$tmp/$fixture/main.meh"; printf 'fn Value() int64 { ret nativeChoice() }\n'; } > "$tmp/$fixture/provider/provider.meh"
		printf '@inc ./provider\nfn main() { println(provider.Value()) }\n' > "$tmp/$fixture/main.meh"
	else
		printf 'fn main() { println(nativeChoice()) }\n' >> "$tmp/$fixture/main.meh"
	fi
done
for backend in '' llvm; do
	for fixture in forward reverse fallback imported multi cpp objc objcpp; do
		if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$tmp/$fixture/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --force -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
		"$bound" -k 2 15 "$tmp/check" > "$tmp/stdout" 2> "$tmp/stderr"
		expected=2; [ "$fixture" != fallback ] || expected=1; [ "$fixture" != multi ] || expected=5
		printf '%s\n' "$expected" | cmp - "$tmp/stdout"
		test ! -s "$tmp/stderr"
	done
	printf 'Native implementation selection: %s passed\n' "${backend:-native}"
done
for conflict in asm fallback shared; do
	mkdir "$tmp/conflict-$conflict"
	cp "$tmp/base/choice.c" "$tmp/base/choice.s" "$tmp/conflict-$conflict/"
	cp "$tmp/base/choice.c" "$tmp/conflict-$conflict/other.c"
	cp "$tmp/base/choice.s" "$tmp/conflict-$conflict/other.s"
	printf 'extern fn nativeChoice() int64\nextern fn nativeOther() int64\n' > "$tmp/conflict-$conflict/main.meh"
	case "$conflict" in
		asm) directives='@impl asm darwin/arm64 nativeChoice "choice.s"
@impl asm darwin/arm64 nativeChoice "other.s"'; expected='conflicting @impl providers' ;;
		fallback) directives='@impl c nativeChoice "choice.c"
@impl c nativeChoice "other.c"'; expected='conflicting @impl providers' ;;
		shared) directives='@impl c nativeChoice "choice.c"
@impl c nativeOther "choice.c"
@impl asm darwin/arm64 nativeChoice "choice.s"'; expected='shared by overridden and retained symbols' ;;
	esac
	printf '%s\nfn main() { println(nativeChoice()) }\n' "$directives" >> "$tmp/conflict-$conflict/main.meh"
	if "$bound" -k 5 300 "$compiler" build "$tmp/conflict-$conflict/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --force -o "$tmp/rejected-output" > "$tmp/rejected" 2>&1; then printf 'accepted %s conflict\n' "$conflict" >&2; exit 1; fi
	grep -Fq "$expected" "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
	test ! -e "$tmp/rejected-output"
done
printf 'Native implementation selection: conflicting/shared providers rejected\n'
