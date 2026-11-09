#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler path required}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d /tmp/meh-hook-exit.XXXXXX)
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Hook exit artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/project"
project="$work/project"
# clean has no stdlib flag; use installed discovery with the same frozen inputs.
mkdir -p "$work/installed/bin"
cp "$compiler" "$work/installed/bin/mehc"
cp -R "$stdlib" "$work/installed/stdlib"
printf 'fn main() int64 { ret 0 }\n' > "$project/main.meh"
cat > "$project/mehkfile" <<'MEH'
@inc mehk
@inc os
fn hook(stage:string)
{
	eprintln("hook {}", stage)
	defer eprintln("deferred {}", stage)
	requested, _ = os.Getenv("MEH_EXIT_STAGE")
	mode, _ = os.Getenv("MEH_EXIT_MODE")
	if requested == stage and mode != "success"
	{
		if mode == "subprocess"
		{
			result, err = os.Run(["sh", "-c", "exit 7"])
			if err != nil or len(result) != 3 { eprintln("subprocess setup failed"); exit(99) }
			exit(atoi(result[2]))
		}
		exit(atoi(mode))
	}
	eprintln("finished {}", stage)
}
fn targets()
{
	p = mehk.Project("hook-exit")
	t = p.Binary("build/probe")
	t.Source("main.meh")
	p.Directory("build")
	mehk.AddProject(p)
	hook("targets")
}
fn targetsDarwin() { hook("platform") }
fn targetsLinux() { hook("platform") }
fn configure() { hook("configure") }
fn after() { hook("after") }
fn cleanup() { hook("cleanup") }
MEH
export MEH_CACHE_DIR="$work/cache"
for stage in targets configure after cleanup; do
	for mode in 7 subprocess 0 success; do
		rm -rf "$project/build"
		mkdir "$project/build"
		printf 'preserve on cleanup failure\n' > "$project/build/clean-sentinel"
		action=build; if [ "$stage" = cleanup ]; then action=clean; fi
		log="$work/$stage-$mode.log"
		actual=0
		if [ "$action" = clean ]; then
			MEH_EXIT_STAGE="$stage" MEH_EXIT_MODE="$mode" "$work/installed/bin/mehc" clean "$project" > "$log" 2>&1 || actual=$?
		else
			MEH_EXIT_STAGE="$stage" MEH_EXIT_MODE="$mode" "$compiler" build "$project" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib > "$log" 2>&1 || actual=$?
		fi
		grep -Fxq "deferred $stage" "$log" || { cat "$log" >&2; exit 1; }
		case "$mode" in
		7|subprocess)
			test "$actual" != 0 || { cat "$log" >&2; printf 'Swallowed %s exit\n' "$stage" >&2; exit 1; }
			grep -Fq 'mehkfile exited with status 7' "$log" || { cat "$log" >&2; exit 1; }
			if grep -q 'SUCCEEDED' "$log"; then cat "$log" >&2; exit 1; fi
			case "$stage" in
			 targets|configure) test ! -e "$project/build/probe";;
			 cleanup) test -f "$project/build/clean-sentinel";;
			esac
			;;
		*) test "$actual" = 0 || { cat "$log" >&2; exit 1; };;
		esac
		if [ "$mode" != success ]; then
			if grep -Fxq "finished $stage" "$log"; then cat "$log" >&2; exit 1; fi
			case "$stage" in
			 targets) forbidden=platform;;
			 configure) forbidden=after;;
			 *) forbidden=unused;;
			esac
			if grep -Fxq "hook $forbidden" "$log"; then cat "$log" >&2; exit 1; fi
		else
			grep -Fxq "finished $stage" "$log" || { cat "$log" >&2; exit 1; }
		fi
	done
done
# Ordinary script execution retains its independent exit-status channel.
for status in 0 7; do
	printf 'fn main() { defer eprintln("script cleanup"); exit(%s); eprintln("unreachable") }\n' "$status" > "$work/script.meh"
	actual=0
	"$compiler" script --stdlib "$stdlib" "$work/script.meh" > "$work/script-$status.log" 2>&1 || actual=$?
	test "$actual" = "$status"
	printf 'script cleanup\n' | cmp - "$work/script-$status.log"
done
printf 'Mehk hook exits: 16 lifecycle cases and ordinary script status/defer controls pass\n'
