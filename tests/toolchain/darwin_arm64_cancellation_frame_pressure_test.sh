#!/bin/bash
set -euo pipefail
compiler=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
unset MEH_RUNTIME MEH_RUNTIME_LIB MEH_BACKEND_OBJECT_ONLY
timeout_bin=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-cancellation-frame-pressure.XXXXXX)
cleanup() {
	status=$?
	if ((status==0)); then rm -rf "$tmp"; else echo "Cancellation frame pressure artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ruby - "$tmp/main.meh" <<'RUBY'
s=<<'MEH'
mut Deaths:int64
mut Calls:int64
class FrameBoundProbe { value:int64; fn init() { self.value=7 }; fn deinit() { Deaths+=1 } }
fn park(ready:chan[int64],gate:chan[int64]) int64 { ready<-1;_=<-gate;ret 13 }
MEH
s+="fn consume(value:borrow[FrameBoundProbe],"+(0...200).map {|i| "p#{i}:int64"}.join(',')+",last:int64) { if value.value!=7 or p0!=1 or p199!=200 or last!=13 { exit(2) }; Calls+=1 }\n"
s+="fn worker(ready:chan[int64],gate:chan[int64]) { consume(new FrameBoundProbe,"+(1..200).to_a.join(',')+",park(ready,gate)) }\n"
s+=<<'MEH'
fn verify(cancelled:bool)
{
	deaths=Deaths;calls=Calls
	ready=new(chan[int64],1);gate=new(chan[int64])
	task=co worker(ready,gate)
	_=<-ready
	if Deaths!=deaths or Calls!=calls { exit(3) }
	if cancelled { cancel(task) } else { gate<-1 }
	wait(task)
	expectedCalls=int64(0);if !cancelled { expectedCalls=1 }
	if Deaths!=deaths+1 or Calls!=calls+expectedCalls { exit(4) }
	free(ready);free(gate)
}
fn main()
{
	for i=0;i<20;i+=1 { verify(false);verify(true) }
	if Deaths!=40 or Calls!=20 { exit(5) }
	println("cancellation frame pressure ok")
}
MEH
File.write(ARGV.fetch(0),s)
RUBY
printf 'cancellation frame pressure ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in native llvm; do
	selected='';if [[ $backend == llvm ]]; then selected=llvm;fi
	for mode in none address thread; do
		options=(--opt=balanced);if [[ $mode != none ]]; then options+=(--sanitize="$mode");fi
		if ! MEH_BACKEND="$selected" MEH_CACHE_DIR="$tmp/cache-$backend-$mode" "$timeout_bin" -k 5 150 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --force "${options[@]}" -o "$tmp/probe" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log";exit 1;fi
		for workers in 1 4; do
			if ! MEHPROCS="$workers" MEH_LEAK=1 TSAN_OPTIONS=halt_on_error=1 ASAN_OPTIONS=halt_on_error=1 "$timeout_bin" -k 5 30 "$tmp/probe" > "$tmp/actual.stdout" 2> "$tmp/actual.stderr"; then cat "$tmp/actual.stdout" "$tmp/actual.stderr";exit 1;fi
			cmp "$tmp/expected.stdout" "$tmp/actual.stdout";cmp "$tmp/expected.stderr" "$tmp/actual.stderr"
			echo "PASS frame pressure $backend $mode workers=$workers"
		done
	done
done
