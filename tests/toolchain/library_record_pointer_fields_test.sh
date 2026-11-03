#!/bin/sh
set -eu
compiler=${1:?usage: library_record_pointer_fields_test.sh COMPILER STDLIB}
stdlib=${2:?usage: library_record_pointer_fields_test.sh COMPILER STDLIB}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-record-pointers.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Record pointer artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'C record pointers: %s\n' "$*" >&2; exit 1; }
cp -R "$root/tests/toolchain/fixtures/library_record_pointer_fields" "$tmp/source"
mkdir "$tmp/library" "$tmp/consumer"
cat > "$tmp/library/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/record-pointers")
	l = p.SharedLibrary("recordptr")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
printf '@mod recordptr\n' > "$tmp/library/exports.meh"
cat "$tmp/source/types.meh" >> "$tmp/library/exports.meh"
sed '1d' "$tmp/source/exports.meh" >> "$tmp/library/exports.meh"
cat "$tmp/source/main.meh" "$tmp/source/types.meh" > "$tmp/consumer/main.meh"
MACOSX_DEPLOYMENT_TARGET=15.0 /usr/bin/as -arch arm64 -o "$tmp/caller.o" "$tmp/source/caller.s"
cat > "$tmp/consumer/mehkfile" <<MEH
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/record-pointers/consumer")
	b = p.Binary("consumer")
	b.Source("main.meh")
	b.LinkFlags("release", "$tmp/caller.o")
	mehk.AddProject(p)
}
MEH
find "$tmp/source" "$tmp/library" "$tmp/consumer" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/caller.o" >> "$tmp/frozen.sha256"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
failed=0
for backend in ${MEH_RECORD_POINTER_BACKENDS:-native llvm}; do
	selection=; [ "$backend" != llvm ] || selection=llvm
	linker=mld; [ "$backend" != llvm ] || linker=${MEH_RECORD_POINTER_LLVM_LINKER:-/usr/bin/ld}
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/library" --stdlib "$stdlib" --runtime full --shared-runtime external --static-stdlib --opt debug --strip never --emit-asm --linker "$linker" --force -o "$tmp/library/librecordptr.dylib" > "$tmp/$backend-library.log" 2>&1; then cat "$tmp/$backend-library.log" >&2; fail "$backend producer failed"; fi
	"$compiler" lib abi "$tmp/library/librecordptr.dylib" > "$tmp/$backend-abi.json"
	version=$(sed -n 's/.*"sharedAbi":\([0-9][0-9]*\).*/\1/p' "$tmp/$backend-abi.json")
	[ -n "$version" ] || fail 'shared ABI version missing'
	nm "$tmp/library/librecordptr.dylib" > "$tmp/$backend.nm"
	c_address=$(awk '$3 == "_recordptr.Echo" { print $1 }' "$tmp/$backend.nm")
	meh_address=$(awk -v name="_meh.abi.$version.recordptr.Echo" '$3 == name { print $1 }' "$tmp/$backend.nm")
	[ -n "$c_address" ] && [ -n "$meh_address" ] && [ "$c_address" != "$meh_address" ] || fail 'C wrapper and private Meh entry were conflated'
	grep -Fq 'meh_list * items;' "$tmp/library/recordptr.h" || fail 'C list field declaration missing'
	grep -Fq 'extern Collections recordptr_echo(Collections arg0)' "$tmp/library/recordptr.h" || fail 'C record-by-value declaration missing'
	if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 180 "$compiler" build "$tmp/consumer" --stdlib "$stdlib" --runtime full --shared-runtime external --static-stdlib --linker "$linker" --force -o "$tmp/program" > "$tmp/$backend-consumer.log" 2>&1; then cat "$tmp/$backend-consumer.log" >&2; fail "$backend consumer failed"; fi
	status=0
	MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/program" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr" || status=$?
	if [ "$status" != 0 ] || [ -s "$tmp/$backend.stdout" ] || ! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		printf 'C record pointers: %s failed (status %s)\n' "$backend" "$status" >&2
		failed=1
	fi
	rm "$tmp/program"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
[ "$failed" = 0 ]
printf 'C record pointers: aggregate calls, collection ownership, opaque handles and private Meh entries passed\n'
