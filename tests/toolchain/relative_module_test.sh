#!/bin/sh
set -eu

compiler=$1
stdlib=$2
# workspaceRoot deliberately honours the outermost mehkfile. Keep this
# standalone project outside a caller's repository-local TMPDIR.
tmp=$(mktemp -d /tmp/meh-relative-module.XXXXXX)
cleanup()
{
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "relative module artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$tmp/project/local" "$tmp/project/helper"
touch "$tmp/project/mehkfile"
printf '%s\n' '@inc ./local' 'fn main() { println(local.Value()) }' >"$tmp/project/main.meh"
printf '%s\n' '@mod local' '@inc helper' 'fn Value() string { ret helper.HelperValue() }' >"$tmp/project/local/local.meh"
printf '%s\n' '@mod helper' 'fn HelperValue() string { ret "relative-module" }' >"$tmp/project/helper/helper.meh"

MEH_CACHE_DIR="$tmp/cache" "$compiler" build --static-runtime --static-stdlib --stdlib "$stdlib" "$tmp/project/main.meh" \
	-o "$tmp/project/app" --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	exit 1
}
[ -x "$tmp/project/app" ]
[ "$($tmp/project/app)" = relative-module ]

# A source nested below a project root may import a root-level module with a
# bare @inc. Standalone bare imports remain stdlib-only, so the mehkfile is
# intentional here.
mkdir -p "$tmp/project/src/tui" "$tmp/project/tui"
printf '%s\n' '@inc tui' 'fn main() { println(tui.Value()) }' >"$tmp/project/src/main.meh"
printf '%s\n' '@mod tui' 'fn Value() string { ret "project-module" }' >"$tmp/project/tui/tui.meh"
printf '%s\n' '@mod tui' 'fn Value() string { ret "nested-module" }' >"$tmp/project/src/tui/tui.meh"
touch "$tmp/project/mehkfile"
MEH_CACHE_DIR="$tmp/cache-bare" "$compiler" check --stdlib "$stdlib" "$tmp/project/src/main.meh" >"$tmp/check.log" 2>&1 || {
	cat "$tmp/check.log" >&2
	exit 1
}
MEH_CACHE_DIR="$tmp/cache-bare" "$compiler" build --static-runtime --static-stdlib --stdlib "$stdlib" "$tmp/project/src/main.meh" \
	-o "$tmp/project/src/app" --force >"$tmp/build-bare.log" 2>&1 || {
	cat "$tmp/build-bare.log" >&2
	exit 1
}
[ "$($tmp/project/src/app)" = project-module ]

# An explicit relative import still selects the competing nested module.
printf '%s\n' '@inc ./tui' 'fn main() { println(tui.Value()) }' >"$tmp/project/src/main.meh"
MEH_CACHE_DIR="$tmp/cache-relative" "$compiler" build --static-runtime --static-stdlib --stdlib "$stdlib" "$tmp/project/src/main.meh" \
	-o "$tmp/project/src/app" --force >"$tmp/build-relative.log" 2>&1 || {
	cat "$tmp/build-relative.log" >&2
	exit 1
}
[ "$($tmp/project/src/app)" = nested-module ]

# Standard modules win over a project module with the same bare name.
mkdir "$tmp/project/strings"
printf '%s\n' '@mod strings' 'fn HasPrefix(value:string,prefix:string) bool { ret false }' >"$tmp/project/strings/strings.meh"
printf '%s\n' '@inc strings' 'fn main() { println(strings.HasPrefix("prefix","pre")) }' >"$tmp/project/src/main.meh"
MEH_CACHE_DIR="$tmp/cache-standard" "$compiler" build --static-runtime --static-stdlib --stdlib "$stdlib" "$tmp/project/src/main.meh" \
	-o "$tmp/project/src/app" --force >"$tmp/build-standard.log" 2>&1 || {
	cat "$tmp/build-standard.log" >&2
	exit 1
}
[ "$($tmp/project/src/app)" = true ]

# Primary-module bindings must not capture local declarations in an import.
mkdir -p "$tmp/project/bindings"
printf '%s\n' '@inc ./bindings' 'mut argv:[]string' 'const label:string = "primary"' 'fn main() { println(bindings.Value()); println(label) }' >"$tmp/project/shadow.meh"
printf '%s\n' '@mod bindings' 'fn Value() int64 { argv = 7; label = 5; ret argv + label }' >"$tmp/project/bindings/bindings.meh"
MEH_CACHE_DIR="$tmp/cache-shadow" "$compiler" check --stdlib "$stdlib" "$tmp/project/shadow.meh" >"$tmp/check-shadow.log" 2>&1 || {
	cat "$tmp/check-shadow.log" >&2
	exit 1
}

echo "relative_module_test: ok"
