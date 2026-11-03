#!/bin/sh
set -eu
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-interface-metadata.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Interface metadata artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'interface metadata: %s\n' "$*" >&2; exit 1; }
cat > "$tmp/check.c" <<'C'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
struct interface { uintptr_t data; uintptr_t *table; };
static void *symbol(void *library, const char *name)
{
	void *address = dlsym(library, name);
	if (!address) { fprintf(stderr, "%s: %s\n", name, dlerror()); exit(1); }
	return address;
}
struct managed_string { int32_t refs; const char *data; uint64_t capacity, length; };
static const uint64_t *descriptor(struct interface value, const char **methods, size_t count)
{
	Dl_info location;
	if (!value.data || !value.table || !value.table[0] || !value.table[1] ||
		!value.table[2] || !dladdr((void *)value.table[2], &location)) {
		fprintf(stderr, "missing interface descriptor after the method slots\n"); exit(1);
	}
	const uint64_t *words = (void *)value.table[2];
	if (words[0] != count) { fprintf(stderr, "incorrect descriptor count\n"); exit(1); }
	for (size_t i = 0; i < count; i++) {
		char prefix[64];
		snprintf(prefix, sizeof(prefix), "%zu:%s0:", strlen(methods[i]), methods[i]);
		int found = 0;
		for (size_t j = 0; j < count; j++) {
			const struct managed_string *key = (void *)(uintptr_t)words[j + 1];
			if (key && key->length >= strlen(prefix) && !memcmp(key->data, prefix, strlen(prefix))) found++;
		}
		if (found != 1) { fprintf(stderr, "missing or duplicate method %s\n", methods[i]); exit(1); }
	}
	return words;
}
int main(int argc, char **argv)
{
	if (argc != 2) return 1;
	__asm__ volatile("mov x28, xzr" ::: "x28");
	void *library = dlopen(argv[1], RTLD_LAZY | RTLD_LOCAL);
	if (!library) { fprintf(stderr, "%s\n", dlerror()); return 1; }
	struct interface (*full)(void) = symbol(library, "meh.abi.9.metatables.FullView");
	struct interface (*partial)(void) = symbol(library, "meh.abi.9.metatables.PartialView");
	struct interface (*other)(void) = symbol(library, "meh.abi.9.metatables.OtherView");
	void (*drop)(struct interface) = symbol(library, "meh.abi.9.metatables.Drop");
	void (*drop_other)(struct interface) = symbol(library, "meh.abi.9.metatables.DropOther");
	int64_t (*count)(void) = symbol(library, "meh.abi.9.metatables.Count");
	struct interface a = full(), b = partial(), c = other();
	const char *all[] = {"read", "write", "close", "size", "deinit"};
	const char *some[] = {"read", "deinit"};
	const uint64_t *first = descriptor(a, all, 5);
	descriptor(b, some, 2);
	if (descriptor(c, all, 5) != first) {
		fprintf(stderr, "interface views do not share their class descriptor\n"); return 1;
	}
	drop(a); drop(b); drop_other(c);
	if (count() != 3) { fprintf(stderr, "interface result ownership differs\n"); return 1; }
	return 0;
}
C
xcrun clang -Wall -Wextra -Werror "$tmp/check.c" -o "$tmp/check"
for order in forward reverse; do
	dir="$tmp/$order"
	mkdir "$dir"
	cat > "$dir/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/metatables")
	l = p.SharedLibrary("metatables")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
	printf '@mod aaametatables\n' > "$dir/exports.meh"
	i=0; step=1
	if [ "$order" = reverse ]; then i=69; step=-1; fi
	while [ "$i" -ge 0 ] && [ "$i" -lt 70 ]; do
		method=missing
		case "$i" in 0) method=read ;; 63) method=write ;; 64) method=close ;; 69) method=size ;; esac
		printf 'interface I%02d { fn %s() int64 }\n' "$i" "$method" >> "$dir/exports.meh"
		i=$((i + step))
	done
	cat >> "$dir/exports.meh" <<'MEH'
mut deaths:int64
class Full
{
	fn read() int64 { ret 1 }
	fn write() int64 { ret 2 }
	fn close() int64 { ret 3 }
	fn size() int64 { ret 4 }
	fn deinit() { deaths += 1 }
}
class Partial { fn read() int64 { ret 1 }; fn deinit() { deaths += 1 } }
fn FullView() I00 { ret new Full }
fn PartialView() I00 { ret new Partial }
fn OtherView() I69 { ret new Full }
fn Drop(value:take I00) {}
fn DropOther(value:take I69) {}
fn Count() int64 { ret deaths }
MEH
	for backend in llvm darwin-arm64; do
		mkdir "$dir/$backend"
		library="$dir/$backend/libmetatables.dylib"
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
			gtimeout -k 5 150 "$compiler" build "$dir" --stdlib "$stdlib" --static-runtime --static-stdlib \
			--strip never --force -o "$library" > "$dir/$backend.build.log" 2>&1; then
			cat "$dir/$backend.build.log" >&2; fail "$order $backend build failed"
		fi
		"$tmp/check" "$library" || fail "$order $backend descriptor or ownership differs"
	done
done
printf 'Interface metadata: counted class method records, declaration order and ownership match LLVM\n'
