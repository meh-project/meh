#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: source_version_snapshot_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}"/meh-source-version.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Source-version artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME='Meh test' GIT_COMMITTER_NAME='Meh test'
export GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_EMAIL=test@example.invalid
real_git=$(command -v git)
git_ref() { "$real_git" -c core.hooksPath=/dev/null "$@"; }
mkdir -p "$tmp/compiler" "$tmp/bin" "$tmp/outside"
cp "$root/mehc/compiler/source_version.meh" "$root/mehc/compiler/source_version_snapshot.meh" "$tmp/compiler/"
cp "$root/tests/toolchain/source_version_snapshot.meh" "$tmp/main.meh"
cat > "$tmp/bin/git" <<'SH'
#!/bin/sh
set -eu
IFS= read -r phase < "$MEH_VERSION_ROOT/phase"
printf '%s' "$phase" >> "$MEH_VERSION_ROOT/calls"
printf '\t%s' "$@" >> "$MEH_VERSION_ROOT/calls"
printf '\n' >> "$MEH_VERSION_ROOT/calls"
if [ -f "$MEH_VERSION_ROOT/fail" ]; then exit 79; fi
exec "$MEH_REAL_GIT" "$@"
SH
chmod +x "$tmp/bin/git"
export MEH_CACHE_DIR="$tmp/cache" CC="$tmp/no-cc" CXX="$tmp/no-cxx"
for backend in '' llvm; do
	fixture="$tmp/fixtures-${backend:-native}"
	mkdir -p "$fixture/a/child" "$fixture/outside"
	git_ref init -q -b main "$fixture/a"
	printf 'original\n' > "$fixture/a/tracked"
	git_ref -C "$fixture/a" add tracked
	git_ref -C "$fixture/a" commit -qm original
	git_ref -C "$fixture/a" tag v1.2.3
	git_ref -C "$fixture/a" worktree add -q --detach "$fixture/linked" HEAD
	printf 'modified\n' > "$fixture/linked/tracked"
	git_ref clone -q --bare "$fixture/a" "$fixture/bare"
	mkdir -p "$fixture/a/nested/child"
	git_ref init -q -b main "$fixture/a/nested"
	printf 'nested\n' > "$fixture/a/nested/tracked"
	git_ref -C "$fixture/a/nested" add tracked
	git_ref -C "$fixture/a/nested" commit -qm nested
	git_ref -C "$fixture/a/nested" tag v9.1.0
	ln -s "$fixture/a" "$fixture/alias"
	MEH_BACKEND="$backend" "$compiler" build "$tmp/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/probe" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
	export MEH_BUILD_DATE=20261212
	export MEH_TEST_VERSION="v1.2.3-$(git -C "$fixture/a" rev-parse HEAD | cut -c1-8)-$MEH_BUILD_DATE"
	PATH="$tmp/bin:$PATH" MEH_REAL_GIT="$real_git" MEH_VERSION_ROOT="$fixture" MEH_LEAK=1 "$tmp/probe" "$fixture" normal > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
	PATH="$tmp/bin:$PATH" MEH_REAL_GIT="$real_git" MEH_VERSION_ROOT="$fixture" MEH_LEAK=1 GIT_DIR=.git "$tmp/probe" "$fixture" env >> "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
	ruby - "$fixture/calls" <<'RUBY'
rows = File.readlines(ARGV.fetch(0)).map { |line| line.chomp.split("\t") }
expected = { 'initial' => 17, 'reuse' => 0, 'fresh' => 3, 'failure' => 1, 'recovery' => 3, 'uncached' => 6, 'environment' => 4 }
expected.each { |phase, count| actual = rows.count { |row| row.first == phase }; abort "#{phase}: expected #{count} Git calls, got #{actual}" unless actual == count }
abort 'unexpected phase' unless rows.all? { |row| expected.key?(row.first) }
puts 'source-version snapshot: exact Git invocation counts passed'
RUBY
	[ "$(grep -c '^meh leak report: 0 object(s) never freed' "$tmp/run.log")" = 2 ] || { cat "$tmp/run.log" >&2; exit 1; }
	cat "$tmp/run.log"
done
