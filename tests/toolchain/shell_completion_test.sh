#!/bin/sh
# Press Tab in clean interactive shells and inspect the arguments they submit.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-completion.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
export TERM=dumb HISTFILE=/dev/null INPUTRC=/dev/null ZDOTDIR="$work"

"$compiler" completion bash > "$work/bash"
"$compiler" completion zsh > "$work/zsh"
"${BASH_FOR_TEST:-bash}" --noprofile --norc -c 'eval "$("$1" completion bash)" && complete -p mehc' bash "$compiler" >/dev/null
zsh -fc 'autoload -Uz compinit; compinit -D; source <("$1" completion zsh); (( $+functions[_mehc] ))' zsh "$compiler"
if "$compiler" completion fish > "$work/out" 2> "$work/err"; then exit 1; fi
grep -q "unknown shell 'fish' (use bash or zsh)" "$work/err"
cd "$work"
mkdir build 'source files'
touch 'two words.txt' 'source files/main.meh'
for shell in "${BASH_FOR_TEST:-bash}" zsh; do
	"$shell" -n "./${shell##*/}"
	expect -f - "$shell" <<'EXPECT'
set shell [lindex $argv 0]
set timeout 5
log_user 0
if {[file tail $shell] eq "bash"} {
	spawn $shell --noprofile --norc -i
	set setup {source ./bash}
} else {
	spawn $shell -f -i
	set setup {autoload -Uz compinit; compinit -D; source ./zsh}
}
# A shell function captures the final argv. Tab has only the sourced script.
send -- "$setup; "
send {PS1='ready> '; unset RPS1; mehc() { printf 'RESULT'; printf '<%s>' "$@"; printf '\n'; }; printf 'Initialised\n'}
send "\r"
expect {
	-re {Initialised\r?\n} {}
	timeout {puts stderr "$shell failed to initialise"; exit 1}
}
proc check {prefix expected} {
	send -- "mehc $prefix\t\r"
	expect {
		-re {RESULT(<[^\r\n]*)\r?\n} {set got $expect_out(1,string)}
		timeout {puts stderr "$::shell timed out completing '$prefix'"; exit 1}
	}
	if {$got ne $expected} {
		puts stderr "$::shell completing '$prefix': expected $expected, got $got"
		exit 1
	}
	expect "ready> "
}
check {buil} {<build>}
check {completion b} {<completion><bash>}
check {completion z} {<completion><zsh>}
check {help cache modules cl} {<help><cache><modules><clear>}
check {tool install --reins} {<tool><install><--reinstall>}
check {module d} {<module><dist>}
check {run src/ --bina} {<run><src/><--binary>}
check {package --archive-format z} {<package><--archive-format><zip>}
check {build --image-format g} {<build><--image-format><gzip>}
check {--vers} {<--version>}
check {ir src/ --static-std} {<ir><src/><--static-stdlib>}
check {build src/ --static-std} {<build><src/><--static-stdlib>}
check {package --format z} {<package><--format><zip>}
check {build --format g} {<build><--format><gzip>}
check {build --format z} {<build><--format><z>}
check {package --format g} {<package><--format><g>}
check {package --format=tar} {<package><--format=tar.gz>}
check {build -Osp} {<build><-Ospeed>}
check {build -vOsi} {<build><-vOsize>}
check {build --define first -Dsecond src/ --static-std} {<build><--define><first><-Dsecond><src/><--static-stdlib>}
check {build --target darwin/arm64,linux/arm6} {<build><--target><darwin/arm64,linux/arm64>}
check {build --target=darwin/arm64,linux/arm6} {<build><--target=darwin/arm64,linux/arm64>}
check {build two\ w} {<build><two words.txt>}
check {build --output two} {<build><--output><two words.txt>}
check {build --output=two} {<build><--output=two words.txt>}
check {build "two w} {<build><two words.txt>}
check {build -osource\ files/ma} {<build><-osource files/main.meh>}
check "build -osour\tma" {<build><-osource files/main.meh>}
check {build -- two} {<build><--><two words.txt>}
check {build -- --static-std} {<build><--><--static-std>}
send "exit\r"
expect eof
EXPECT
done
