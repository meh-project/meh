#!/bin/sh
set -eu
compiler=${1:?usage: entry_classification_test.sh COMPILER STDLIB [CACHE] [all|native|llvm]}
stdlib=${2:?usage: entry_classification_test.sh COMPILER STDLIB [CACHE] [all|native|llvm]}
backend_mode=${4:-all}
case "$backend_mode" in
	all) backends='native llvm' ;;
	native|llvm) backends=$backend_mode ;;
	*) echo 'entry classification: backend must be all, native or llvm' >&2; exit 2 ;;
esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-entry-classification.XXXXXX")
cache=${3:-"$tmp/cache"}
ir_reader=
cleanup() {
	rc=$?
	if [ -n "$ir_reader" ]; then kill "$ir_reader" 2>/dev/null || true; wait "$ir_reader" 2>/dev/null || true; fi
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"; else echo "entry classification artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp -R "$root/tests/toolchain/fixtures/entry_classification" "$tmp/fixtures"
mkdir "$tmp/unit"
cp "$tmp/fixtures/unit.meh" "$tmp/unit/unit.meh"
printf '@mod main\n@inc syntax\n' > "$tmp/unit/producer.meh"
sed -n '/^fn IsModuleVariableDeclaration(/,/^}/p' "$root/mehc/compiler/declaration_kinds.meh" >> "$tmp/unit/producer.meh"
sed -n '/^fn hasEntryPoint(/,/^}/p; /^fn hasTopLevelStatements(/,/^}/p' "$root/mehc/build_spec.meh" >> "$tmp/unit/producer.meh"
for variant in plain typed blank zero library; do
	mkdir "$tmp/$variant"
	case "$variant" in
		plain) cp "$tmp/fixtures/initialiser.meh" "$tmp/$variant/main.meh" ;;
		typed) sed 's/^value =/value:int64 =/' "$tmp/fixtures/initialiser.meh" > "$tmp/$variant/main.meh" ;;
		blank) sed 's/^value =/_ =/' "$tmp/fixtures/initialiser.meh" > "$tmp/$variant/main.meh" ;;
		zero|library) cp "$tmp/fixtures/$variant.meh" "$tmp/$variant/main.meh" ;;
	esac
done
mkdir "$tmp/rejected"
printf 'fn main() {}\nvalue = 17\n' > "$tmp/rejected/main.meh"
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
find "$tmp/fixtures" "$tmp/unit" "$tmp/plain" "$tmp/typed" "$tmp/blank" "$tmp/zero" "$tmp/library" "$tmp/rejected" \
	-type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
printf 'initialiser ran\n' > "$tmp/initialiser.stdout"
: > "$tmp/empty.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
printf '!<arch>\n' > "$tmp/archive.magic"
printf 'entry predicates: 25 parser-backed declaration and statement cases pass\n' > "$tmp/unit.expected.stdout"
if [ "$backend_mode" != llvm ]; then
	if ! MEH_BACKEND= MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" build "$tmp/unit" \
	--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld --force -o "$tmp/unit-test" \
	> "$tmp/unit.build.log" 2>&1; then cat "$tmp/unit.build.log" >&2; exit 1; fi
	MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/unit-test" > "$tmp/unit.stdout" 2> "$tmp/unit.stderr"
	cmp "$tmp/unit.expected.stdout" "$tmp/unit.stdout"
	cmp "$tmp/expected.stderr" "$tmp/unit.stderr"
	rm "$tmp/unit-test"
	for variant in plain typed blank zero library; do
		if ! "$timeout" -k 2 30 "$compiler" check "$tmp/$variant/main.meh" --stdlib "$stdlib" \
			> "$tmp/$variant.check.log" 2>&1; then cat "$tmp/$variant.check.log" >&2; exit 1; fi
	done
	check_rc=0
	"$timeout" -k 2 30 "$compiler" check "$tmp/rejected/main.meh" --stdlib "$stdlib" > "$tmp/rejected.check.log" 2>&1 || check_rc=$?
	[ "$check_rc" -eq 1 ] && grep -Fq "top-level statements are not allowed when 'fn main' is defined" "$tmp/rejected.check.log"
fi
entry_ir() {
	mkfifo "$tmp/ir.pipe"
	awk '/define void @meh[.]user[.]main\(|call i64 @mehfn[.]initialiseValue\(/ { print }' \
		< "$tmp/ir.pipe" > "$tmp/entry.ir.matches" &
	ir_reader=$!
	if ! MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" emit-ir "$1" --stdlib "$stdlib" \
		--runtime full --debug-info --force -o "$tmp/ir.pipe" > "$tmp/entry.ir.log" 2>&1; then
		cat "$tmp/entry.ir.log" >&2; exit 1
	fi
	wait "$ir_reader"
	ir_reader=
	rm "$tmp/ir.pipe"
}
for backend in $backends; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	for variant in plain typed blank zero library; do
		output="$tmp/$backend-$variant"
		if [ "$variant" = library ]; then output="$output.a"; fi
		if ! MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" build "$tmp/$variant/main.meh" \
			--stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$output" \
			> "$tmp/$backend-$variant.build.log" 2>&1; then cat "$tmp/$backend-$variant.build.log" >&2; exit 1; fi
		dd if="$output" of="$tmp/actual.magic" bs=8 count=1 2>/dev/null
		if [ "$variant" = library ]; then
			cmp "$tmp/archive.magic" "$tmp/actual.magic"
		else
			if cmp -s "$tmp/archive.magic" "$tmp/actual.magic"; then echo "$backend $variant produced a library" >&2; exit 1; fi
			MEH_LEAK=1 "$timeout" -k 2 20 "$output" > "$tmp/actual.stdout" 2> "$tmp/actual.stderr"
			expected="$tmp/initialiser.stdout"
			if [ "$variant" = zero ]; then expected="$tmp/empty.stdout"; fi
			cmp "$expected" "$tmp/actual.stdout"
			cmp "$tmp/expected.stderr" "$tmp/actual.stderr"
		fi
		rm "$output"
		if [ "$backend" = llvm ]; then
			entry_ir "$tmp/$variant/main.meh"
			if [ "$variant" = library ]; then
				[ ! -s "$tmp/entry.ir.matches" ]
			else
				grep -Fq 'define void @meh.user.main(' "$tmp/entry.ir.matches"
				if [ "$variant" != zero ]; then grep -Fq 'call i64 @mehfn.initialiseValue(' "$tmp/entry.ir.matches"; fi
			fi
		fi
	done
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.check.log"
echo "entry classification: $backend_mode controls pass"
