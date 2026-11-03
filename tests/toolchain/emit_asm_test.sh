#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
case $(uname -s):$(uname -m) in Darwin:arm64) ;; *) echo 'emit assembly: requires Darwin/arm64'; exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-emit-asm.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'assembly test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for backend in '' llvm; do
	name=${backend:-direct}
	mkdir "$tmp/$name"
	export MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache-$name"
	source="$tmp/$name/main.meh"
	output="$tmp/$name/program with spaces"
	printf 'fn main() { println(42) }\n' > "$source"
	build() {
		if ! "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$output" "$@" > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2
			exit 1
		fi
	}
	build --emit-asm
	test "$("$output")" = 42
	test -s "$output.s"
	/usr/bin/clang -target arm64-apple-macos11 -c "$output.s" -o "$tmp/$name/reassembled.o"
	cp "$output.s" "$tmp/$name/expected.s"
	# Restore both outputs from the same cache record, without regeneration.
	rm "$output" "$output.s"
	build --emit-asm
	grep -q 'up to date (cached)' "$tmp/build.log"
	cmp "$output.s" "$tmp/$name/expected.s"
	test "$("$output")" = 42
	sidecar_identity=$(/usr/bin/stat -f '%i:%m' "$output.s")
	build --emit-asm
	grep -q 'up to date (cached)' "$tmp/build.log"
	[ "$(/usr/bin/stat -f '%i:%m' "$output.s")" = "$sidecar_identity" ] || { echo 'unchanged sidecar was rewritten' >&2; exit 1; }
	printf 'corrupt sidecar\n' > "$output.s"
	build --emit-asm
	cmp "$output.s" "$tmp/$name/expected.s"
	printf 'fn main() { println(84) }\n' > "$source"
	build --emit-asm
	test "$("$output")" = 84
	if cmp -s "$output.s" "$tmp/$name/expected.s"; then echo 'stale assembly survived source edit' >&2; exit 1; fi
	output="$tmp/$name/ordinary"
	build
	test ! -e "$output.s"
	output="$tmp/$name/blocked"
	mkdir "$output.s"
	if "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --emit-asm -o "$output" > "$tmp/error.log" 2>&1; then exit 1; fi
	grep -q 'assembly sidecar' "$tmp/error.log"
	# Declarative cloning must retain the option for both library kinds.
	library="$tmp/$name/library"
	mkdir "$library"
	cat > "$library/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/assembly")
	a = p.StaticLibrary("small")
	a.Source("exports.meh")
	d = p.SharedLibrary("shared")
	d.Source("exports.meh")
	mehk.AddProject(p)
}
EOF
	printf 'fn Answer() int64 { ret 42 }\n' > "$library/exports.meh"
	if ! "$compiler" build "$library" --stdlib "$root/stdlib" --static-runtime --static-stdlib --emit-asm --strip never > "$tmp/library.log" 2>&1; then
		cat "$tmp/library.log" >&2
		exit 1
	fi
	for suffix in libsmall.a libshared.dylib; do
		test -s "$library/$suffix.s"
		/usr/bin/clang -target arm64-apple-macos11 -c "$library/$suffix.s" -o "$tmp/reassembled-library.o"
	done
done
echo 'emit assembly: direct and LLVM sidecars, reassembly, cache restoration and diagnostics pass'
