#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: source_version_startup_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}"/meh-version-startup.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Version startup artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_CEILING_DIRECTORIES
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME='Meh test' GIT_COMMITTER_NAME='Meh test'
export GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_EMAIL=test@example.invalid
real_git=$(command -v git)
git_ref() { "$real_git" -c core.hooksPath=/dev/null "$@"; }
project="$tmp/project with spaces"
mkdir -p "$project/nested" "$tmp/bin"
cat > "$project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("local/version-startup")
	a = p.Binary("first"); a.Source("main.meh")
	b = p.Binary("second"); b.Source("nested/main.meh")
	mehk.AddProject(p)
}
MEH
printf '%s\n' '@inc os' 'fn main() { println(build.Version()); println(build.Version()) }' > "$project/main.meh"
cp "$project/main.meh" "$project/nested/main.meh"
printf '/nested/\n' > "$project/.gitignore"
git_ref init -q -b main "$project"
git_ref -C "$project" add .
git_ref -C "$project" commit -qm parent
git_ref -C "$project" tag v6.7.8
git_ref init -q -b main "$project/nested"
git_ref -C "$project/nested" add .
git_ref -C "$project/nested" commit -qm nested
git_ref -C "$project/nested" tag v8.9.0
cat > "$tmp/bin/git" <<'SH'
#!/bin/sh
set -eu
printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$MEH_VERSION_CALLS"
exec "$MEH_REAL_GIT" "$@"
SH
chmod +x "$tmp/bin/git"
export MEH_CACHE_DIR="$tmp/cache" CC="$tmp/no-cc" CXX="$tmp/no-cxx"
for pass in cold warm; do
	PATH="$tmp/bin:$PATH" MEH_REAL_GIT="$real_git" MEH_VERSION_CALLS="$tmp/$pass.calls" "$compiler" build "$project" --stdlib "$root/stdlib" --static-runtime --static-stdlib > "$tmp/$pass.log" 2>&1 || { cat "$tmp/$pass.log" >&2; exit 1; }
	[ "$("$project/first")" = "$(printf 'v6.7.8\nv6.7.8')" ] || { echo 'parent version mismatch' >&2; exit 1; }
	[ "$("$project/second")" = "$(printf 'v8.9.0\nv8.9.0')" ] || { echo 'nested version mismatch' >&2; exit 1; }
	ruby - "$tmp/$pass.calls" "$project" <<'RUBY'
rows = File.readlines(ARGV.fetch(0)).map { |line| line.chomp.split("\t") }
[File.realpath(ARGV.fetch(1)), File.realpath(ARGV.fetch(1) + '/nested')].each do |repo|
 relevant = rows.select { |row| row[1] == repo }
 abort "expected one metadata snapshot for #{repo}, got #{relevant.length} Git queries" unless relevant.length == 3 && relevant.map { |r| r[2] }.sort == %w[rev-parse status tag]
end
RUBY
done
grep -q 'up to date (cached)' "$tmp/warm.log" || { cat "$tmp/warm.log" >&2; exit 1; }
echo 'source-version startup: parent/nested identities, one snapshot each, cold/warm builds passed'
