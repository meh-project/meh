#!/bin/sh
set -eu
compiler=${1:?usage: unique_handle_arguments_test.sh COMPILER STDLIB}
stdlib=${2:?usage: unique_handle_arguments_test.sh COMPILER STDLIB}
timeout=$(command -v gtimeout || command -v timeout)
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
temporary_root=${TMPDIR:-"$root/.bench-work"}
mkdir -p "$temporary_root"
tmp=$(mktemp -d "$temporary_root/meh-unique-arguments.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Unique argument artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for test in positive negative c-take; do
	mkdir "$tmp/$test"
	printf '@mod handles\n' > "$tmp/$test/main.meh"
done
for kind in Channel Mutex Group Buffer; do
	case "$kind" in
		Channel) type='chan[int64]'; fresh='new(chan[int64], 1)' ;;
		Mutex) type=mutex; fresh='new mutex' ;;
		Group) type=waitgroup; fresh='new waitgroup' ;;
		Buffer) type=buffer; fresh='new buffer(8)' ;;
	esac
	cat > "$tmp/common" <<EOF
fn Observe$kind(value:borrow[$type]) {}
extern fn Foreign$kind(value:borrow[$type])
fn Make$kind() $type { ret $fresh }
fn Alias$kind(value:borrow[$type]) borrow(value) $type { ret value }
fn Consume$kind(value:take $type) { free(value) }
class Holder$kind { value:$type }
class Observer$kind
{
	fn init(value:borrow[$type]) {}
	fn Inspect(value:borrow[$type]) {}
	fn Consume(value:take $type) { free(value) }
}
class Taking$kind { fn init(value:take $type) { free(value) } }
EOF
	cat "$tmp/common" >> "$tmp/positive/main.meh"
	cat "$tmp/common" >> "$tmp/negative/main.meh"
	cat >> "$tmp/positive/main.meh" <<EOF
fn Derived$kind(holder:borrow[Holder$kind]) { Observe$kind(holder.value) }
fn Positive$kind()
{
	value = $fresh
	Observe$kind(value)
	Foreign$kind(value)
	handles.Observe$kind(value)
	Observe$kind(Alias$kind(value))
	observer = new Observer$kind(value)
	observer.Inspect(value)
	callback = Observe$kind
	callback(value)
	free(value)
	Consume$kind($fresh)
	Consume$kind(Make$kind())
	handles.Consume$kind($fresh)
	consumer = Consume$kind
	consumer(Make$kind())
	explicit:fn (value:take $type) = Consume$kind
	explicit(Make$kind())
	observer.Consume($fresh)
	owner = new Taking$kind(Make$kind())
}
EOF
	cat >> "$tmp/negative/main.meh" <<EOF
fn Negative$kind()
{
	Observe$kind($fresh)
	Observe$kind(Make$kind())
	Foreign$kind($fresh)
	Foreign$kind(Make$kind())
	handles.Observe$kind($fresh)
	handles.Observe$kind(Make$kind())
	handles.Foreign$kind($fresh)
	handles.Foreign$kind(Make$kind())
	observer = new Observer$kind($fresh)
	other = new Observer$kind(Make$kind())
	observer.Inspect($fresh)
	observer.Inspect(Make$kind())
	callback = Observe$kind
	callback($fresh)
	callback(Make$kind())
}
EOF
	printf 'extern fn Invalid%s(value:take %s)\n' "$kind" "$type" >> "$tmp/c-take/main.meh"
done
printf 'class Payload {}\nextern fn InvalidText(value:take string)\nextern fn InvalidClass(value:take Payload)\n' >> "$tmp/c-take/main.meh"
if ! "$timeout" -k 2 30 "$compiler" check "$tmp/positive/main.meh" --stdlib "$stdlib" > "$tmp/positive.log" 2>&1; then cat "$tmp/positive.log" >&2; exit 1; fi
for test in negative c-take; do
	if "$timeout" -k 2 30 "$compiler" check "$tmp/$test/main.meh" --stdlib "$stdlib" > "$tmp/$test.log" 2>&1; then cat "$tmp/$test.log" >&2; exit 1; fi
	case "$test" in
		negative) expected=56; message='error: temporary explicit handle passed to a borrowed parameter; bind it to a variable and free it explicitly' ;;
		c-take) expected=6; message='error: raw C extern parameters cannot use take ownership; declare a borrowed parameter' ;;
	esac
	count=$(grep -Fc "$message" "$tmp/$test.log" || :)
	if [ "$count" != "$expected" ]; then cat "$tmp/$test.log" >&2; exit 1; fi
	other=$(grep -c 'error:' "$tmp/$test.log" || :)
	if [ "$other" != "$expected" ]; then cat "$tmp/$test.log" >&2; exit 1; fi
done
printf 'Unique handle call arguments passed\n'
