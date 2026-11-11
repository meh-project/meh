#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
SEED=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/build/standalone-v0/mehc}}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-scaffold.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

fail()
{
	echo "scaffold_test: $*" >&2
	exit 1
}

[ -x "$SEED" ] || fail "stage1 compiler not found: $SEED"

MEH="$TMP/mehc"
MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$TMP/cache" "$SEED" build "$ROOT/mehc" \
		--stdlib "$ROOT/stdlib" -o "$MEH" --force >/dev/null 2>"$TMP/stage2.log" || {
		cat "$TMP/stage2.log" >&2
		fail "could not build a fresh stage2 compiler"
}

# Exercise the installed compiler rather than only its build-tree binary.
# Supplying -o installs the freshly bootstrapped executable unchanged.
compiler_prefix="$TMP/compiler-prefix"
MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$TMP/cache" "$MEH" install --stdlib "$ROOT/stdlib" --prefix "$compiler_prefix" \
		-o "$MEH" "$ROOT/mehc" >/dev/null 2>"$TMP/install.log" || {
	cat "$TMP/install.log" >&2
	fail "could not install the fresh stage2 compiler"
}
MEH="$compiler_prefix/bin/mehc"
[ -x "$MEH" ] || fail "installed stage2 compiler was not produced"

run_meh()
{
	mkdir -p "$TMP/embedded-tmp"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		TMPDIR="$TMP/embedded-tmp" MEH_CACHE_DIR="$TMP/cache" "$MEH" "$@"
}

run_meh_without_git_author()
{
	mkdir -p "$TMP/embedded-tmp" "$TMP/no-git-home"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
		-u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL -u EMAIL \
		HOME="$TMP/no-git-home" XDG_CONFIG_HOME="$TMP/no-git-config" \
		GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
		GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true \
		TMPDIR="$TMP/embedded-tmp" MEH_CACHE_DIR="$TMP/cache" "$MEH" "$@"
}

no_author_project="$TMP/no-author-project"
if run_meh_without_git_author new "$no_author_project" >"$TMP/no-author.out" 2>"$TMP/no-author.err"; then
	fail "new accepted an unavailable Git author identity"
fi
grep -q 'Git author identity is not configured' "$TMP/no-author.err" || {
	cat "$TMP/no-author.err" >&2
	fail "new did not explain how to configure a Git author identity"
}
if git -C "$no_author_project" diff --cached --quiet; then :; else
	fail "new staged files without a Git author identity"
fi

export GIT_AUTHOR_NAME='Meh Scaffold Test'
export GIT_AUTHOR_EMAIL='scaffold-test@example.invalid'
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

project="$TMP/parent/hello-project"
run_meh new "$project" >/dev/null || fail "new failed"
for file in main.meh mehkfile README.md .gitignore; do
	test -f "$project/$file" || fail "new did not create $file"
done
git -C "$project" rev-parse --is-inside-work-tree | grep -qx true || fail "new did not initialise Git"
test "$(git -C "$project" rev-list --count HEAD)" = 1 || fail "new did not create one commit"
test "$(git -C "$project" log -1 --format=%s)" = 'Initial commit' || fail "new commit message is wrong"
git -C "$project" show --format= --name-only HEAD | sed '/^$/d' | sort >"$TMP/new-files"
expected_new_files=$(printf '%s\n' .gitignore README.md main.meh mehkfile | sort)
test "$(cat "$TMP/new-files")" = "$expected_new_files" || fail "new commit contains unexpected files"
grep -q 'println("Hello, Meh!")' "$project/main.meh" || fail "main template is wrong"
grep -q 'p = mehk.Project("local/hello-project")' "$project/mehkfile" || {
	sed -n '1,80p' "$project/mehkfile" >&2
	fail "module template is wrong"
}
grep -q 'b = p.Binary("hello-project")' "$project/mehkfile" || fail "binary template is wrong"
grep -q 'b.Source("main.meh")' "$project/mehkfile" || fail "source template is wrong"
grep -qx '/hello-project' "$project/.gitignore" || fail "gitignore misses binary"

explicit_plain="$TMP/explicit-plain"
run_meh new --template plain "$explicit_plain" >/dev/null || fail "new with explicit plain template failed"
cmp -s "$project/main.meh" "$explicit_plain/main.meh" || fail "explicit plain changed main.meh"

args_project="$TMP/args-project"
run_meh new -t args "$args_project" >/dev/null || fail "new with args template failed"
run_meh check "$args_project" >/dev/null || fail "args template did not check"
run_meh build "$args_project" --force >/dev/null || fail "args template did not build"
test "$("$args_project/args-project")" = 'Hello, world!' || fail "args template default greeting is wrong"
test "$("$args_project/args-project" --name Ada)" = 'Hello, Ada!' || fail "args template long name option is wrong"
test "$("$args_project/args-project" -n Ada)" = 'Hello, Ada!' || fail "args template short name option is wrong"
args_help=$("$args_project/args-project" --help)
echo "$args_help" | grep -q -- '--name' || fail "args template help misses --name"
echo "$args_help" | grep -q -- '-n' || fail "args template help misses -n"
grep -q '^@inc args$' "$args_project/main.meh" || fail "args template misses args import"
grep -q '^@inc args$' "$args_project/main.meh" || fail "args template misses args qualified import"
grep -q 'root = new args.Command' "$args_project/main.meh" || fail "args template does not use Command"

library_project="$TMP/library-project"
run_meh new --template library "$library_project" >/dev/null || fail "new with library template failed"
run_meh check "$library_project" >/dev/null || fail "library template did not check"
run_meh build "$library_project" --force >/dev/null || fail "library template did not build"
grep -q '^fn Hello() string$' "$library_project/main.meh" || fail "library template misses Hello function"
grep -q 'ret "Hello, Meh!"' "$library_project/main.meh" || fail "library template greeting is wrong"
grep -q 'b = p.StaticLibrary("library-project")' "$library_project/mehkfile" || fail "library template target is wrong"
test ! -e "$library_project/library-project" || fail "library template produced an executable"
static_library="$library_project/liblibrary-project.a"
test -f "$static_library" || fail "static library output missing"
grep -q 'liblibrary-project.a' "$library_project/README.md" || fail "static library README misses archive guidance"
grep -q 'Hello' "$library_project/README.md" || fail "static library README misses exported function"

alias_project="$TMP/lib-alias-project"
run_meh new -t lib "$alias_project" >/dev/null || fail "new with lib alias failed"
grep -q 'b = p.StaticLibrary("lib-alias-project")' "$alias_project/mehkfile" || fail "lib alias target is wrong"
cmp -s "$library_project/main.meh" "$alias_project/main.meh" || fail "lib alias source differs from library template"

web_project="$TMP/web-project"
mkdir "$web_project"
run_meh init -t web "$web_project" >/dev/null || fail "init with web template failed"
run_meh check "$web_project" >/dev/null || fail "web template did not check"
run_meh build "$web_project" --force >/dev/null || fail "web template did not build"
grep -q '^@inc http$' "$web_project/main.meh" || fail "web template misses http import"
grep -q '^@inc http$' "$web_project/main.meh" || fail "web template misses http qualified import"
grep -q 'ListenAndServe("127.0.0.1", 8080' "$web_project/main.meh" || fail "web template listener is wrong"
grep -q 'Hello, Meh!' "$web_project/main.meh" || fail "web template greeting is wrong"

shared_project="$TMP/shared-project"
mkdir "$shared_project"
run_meh init --template shared "$shared_project" >/dev/null || fail "init with shared template failed"
run_meh check "$shared_project" >/dev/null || fail "shared template did not check"
run_meh build "$shared_project" --force >/dev/null || fail "shared template did not build"
grep -q '^fn Hello() string$' "$shared_project/main.meh" || fail "shared template misses Hello function"
grep -q 'b = p.SharedLibrary("shared-project")' "$shared_project/mehkfile" || fail "shared template target is wrong"
grep -q 'libshared-project.dylib' "$shared_project/README.md" || fail "shared library README misses macOS output"
grep -q 'libshared-project.so' "$shared_project/README.md" || fail "shared library README misses Unix output"
case "$(uname -s)" in
Darwin) shared_library="$shared_project/libshared-project.dylib" ;;
*) shared_library="$shared_project/libshared-project.so" ;;
esac
test -f "$shared_library" || fail "shared library output missing"

templates_expected=$(printf '%s\n' \
	'Available templates:' \
	'  plain  Basic Hello World project' \
	'  args   CLI application using the args package' \
	'  library  Static library starter (lib is an alias)' \
	'  shared   Shared library starter' \
	'  web    HTTP server using the http package')
test "$(run_meh new -L)" = "$templates_expected" || fail "new template listing is wrong"
test "$(run_meh init --list-templates)" = "$templates_expected" || fail "init template listing is wrong"

invalid_template_new="$TMP/invalid-template-new"
if run_meh new --template invalid "$invalid_template_new" >/dev/null 2>&1; then
	fail "new accepted an invalid template"
fi
test ! -e "$invalid_template_new" || fail "new created a directory for an invalid template"
invalid_template_init="$TMP/invalid-template-init"
mkdir "$invalid_template_init"
if run_meh init -t invalid "$invalid_template_init" >/dev/null 2>&1; then
	fail "init accepted an invalid template"
fi
for generated in main.meh mehkfile README.md .gitignore; do
	test ! -e "$invalid_template_init/$generated" || fail "init wrote $generated for an invalid template"
done

list_new_dir="$TMP/list-new-dir"
if run_meh new -L --template args "$list_new_dir" >/dev/null 2>&1; then
	fail "new accepted a listing combination"
fi
test ! -e "$list_new_dir" || fail "new touched the filesystem for a listing combination"
list_init_dir="$TMP/list-init-dir"
mkdir "$list_init_dir"
if run_meh init --list-templates "$list_init_dir" >/dev/null 2>&1; then
	fail "init accepted a listing positional"
fi
for generated in main.meh mehkfile README.md .gitignore; do
	test ! -e "$list_init_dir/$generated" || fail "init wrote $generated for a listing positional"
done

if run_meh new --list-templates --template plain >/dev/null 2>&1; then
	fail "new accepted a listing template selector without a directory"
fi
if run_meh new >/dev/null 2>&1; then
	fail "new accepted a missing directory"
fi

mkdir -p "$project/assets/nested"
printf 'asset data\n' >"$project/assets/nested/value.txt"
perl -0pi -e 's/\tp.Document\("README.md"\)/\tp.Asset("assets")\n\tp.Document("README.md")/' "$project/mehkfile"

explicit_new="$TMP/explicit-new"
run_meh new "$explicit_new" example.co.uk/group-name/product_name >/dev/null || fail "new with an explicit module failed"
grep -q 'p = mehk.Project("example.co.uk/group-name/product_name")' "$explicit_new/mehkfile" || fail "new did not preserve its explicit module"
nested_new="$TMP/nested-new"
run_meh new "$nested_new" example.com/group/media/png >/dev/null || fail "new with a nested module failed"
grep -q '^module example.com/group/media/png$' "$nested_new/meh.mod" || fail "new did not preserve a nested module"

run_meh build "$project" --force >/dev/null || fail "generated project did not build"
test "$("$project/hello-project")" = 'Hello, Meh!' || fail "generated project did not run"
test ! -e "$project/hello-project.mehi" || fail "build metadata escaped the cache"
prefix="$TMP/prefix"
run_meh install --prefix "$prefix" "$project" >/dev/null || fail "generated project did not install"
test -x "$prefix/bin/hello-project" || fail "installed binary missing"
run_meh package "$project" >/dev/null || fail "generated project did not package"
case "$(uname -s)" in
Darwin) package_os=darwin ;;
FreeBSD) package_os=freebsd ;;
OpenBSD) package_os=openbsd ;;
NetBSD) package_os=netbsd ;;
*) package_os=linux ;;
esac
case "$(uname -m)" in
arm64|aarch64) package_arch=arm64 ;;
amd64|x86_64) package_arch=x86_64 ;;
*) package_arch=x86_64 ;;
esac
archive="$project/dist/hello-project-dev-dirty-$package_os-$package_arch.tgz"
test -f "$archive" || fail "package archive missing"

# An omitted package directory means the current project, never the host root.
rm -f "$archive"
(
	cd "$project"
	run_meh package >/dev/null
) || fail "default-directory package failed"
test -f "$archive" || fail "default package archive missing"
tar -tzf "$archive" >"$TMP/package-list" || fail "could not list default package archive"
grep -q '^hello-project/' "$TMP/package-list" || fail "default package misses project root"
if grep -Eq '^(usr|home|Users)/' "$TMP/package-list"; then
	cat "$TMP/package-list" >&2
	fail "default package included host paths"
fi
if grep -Eq '(^|/)\.meh(/|$)' "$TMP/package-list"; then
	cat "$TMP/package-list" >&2
	fail "package included a compiler cache directory"
fi
grep -q 'hello-project/share/hello-project/assets/nested/value.txt' "$TMP/package-list" || fail "package misses ordinary nested asset"
# Generated content has a small budget; provider payload must match the
# declared installation exactly, independently of its compression ratio.
case "$package_os" in darwin) provider_extension=dylib ;; *) provider_extension=so ;; esac
for provider in runtime std; do
	member="hello-project/lib/libmeh_$provider.$provider_extension"
	test "$(grep -Fxc "$member" "$TMP/package-list")" = 1 || fail "package must contain exactly one $provider provider"
done
mkdir "$TMP/package-content"
tar -xzf "$archive" -C "$TMP/package-content" || fail "could not inspect package payload"
ruby - "$TMP/package-content/hello-project" "$prefix" "$provider_extension" <<'RUBY' || fail "package content or provider payload differs"
root, installed, extension = ARGV
providers = %w[runtime std].map { |name| "lib/libmeh_#{name}.#{extension}" }
generated_bytes = 0
Dir.glob("#{root}/**/*").select { |path| File.file?(path) }.each do |path|
	relative = path.delete_prefix(root + '/')
	if providers.include?(relative)
		raise "provider differs: #{relative}" unless File.size(path) > 0 && File.binread(path) == File.binread("#{installed}/#{relative}")
	elsif File.basename(path).match?(/\Alibmeh_(runtime|std).*\.(dylib|so)\z/)
		raise "unexpected provider: #{relative}"
	else
		generated_bytes += File.size(path)
	end
end
raise "generated content exceeds 2 MiB: #{generated_bytes}" unless generated_bytes < 2 * 1024 * 1024
RUBY

existing_dir="$TMP/existing-dir"
mkdir "$existing_dir"
if run_meh new "$existing_dir" >/dev/null 2>&1; then
	fail "new accepted an existing directory"
fi
test -d "$existing_dir" || fail "new modified an existing directory"
existing_file="$TMP/existing-file"
printf 'keep\n' > "$existing_file"
if run_meh new "$existing_file" >/dev/null 2>&1; then
	fail "new accepted an existing file"
fi
test "$(cat "$existing_file")" = keep || fail "new modified an existing file"

init_dir="$TMP/init-project"
mkdir "$init_dir"
run_meh init "$init_dir" >/dev/null || fail "init failed"
test -f "$init_dir/main.meh" || fail "init did not scaffold an existing directory"
test "$(git -C "$init_dir" rev-list --count HEAD)" = 1 || fail "init did not create one commit outside a worktree"
test "$(git -C "$init_dir" log -1 --format=%s)" = 'Initial commit' || fail "init commit message is wrong"

explicit_init="$TMP/explicit-init"
mkdir "$explicit_init"
run_meh init "$explicit_init" example.com/team/tool >/dev/null || fail "init with an explicit module failed"
grep -q 'p = mehk.Project("example.com/team/tool")' "$explicit_init/mehkfile" || fail "init did not preserve its explicit module"

default_dir="$TMP/default-project"
mkdir "$default_dir"
(
	cd "$default_dir"
	run_meh init >/dev/null
) || fail "init default directory failed"
test -f "$default_dir/mehkfile" || fail "init default directory did not scaffold"

worktree="$TMP/worktree"
mkdir "$worktree" "$worktree/nested"
git -C "$worktree" init >/dev/null
run_meh init "$worktree/nested" >/dev/null || fail "init in a worktree failed"
test ! -e "$worktree/nested/.git" || fail "init created a nested Git repository"
if git -C "$worktree" rev-parse --verify HEAD >/dev/null 2>&1; then
	fail "init in a worktree created a commit"
fi
if git -C "$worktree" diff --cached --quiet; then :; else
	fail "init in a worktree staged files"
fi

invalid_index=0
for malformed_module in example.com example.com/group example/group/name example..com/group/product example.com//group /example.com/group/product example.com/group/product/ 'example.com/group name' example.com/group.name/product example.com/_group/product example.com/group/product-; do
	invalid_index=$((invalid_index + 1))
	invalid_new="$TMP/invalid-new-$invalid_index"
	if run_meh new "$invalid_new" "$malformed_module" >/dev/null 2>&1; then
		fail "new accepted malformed module $malformed_module"
	fi
	test ! -e "$invalid_new" || fail "new created a directory for malformed module $malformed_module"
	invalid_init="$TMP/invalid-init-$invalid_index"
	mkdir "$invalid_init"
	if run_meh init "$invalid_init" "$malformed_module" >/dev/null 2>&1; then
		fail "init accepted malformed module $malformed_module"
	fi
	for generated in main.meh mehkfile README.md .gitignore; do
		test ! -e "$invalid_init/$generated" || fail "init wrote $generated for malformed module $malformed_module"
	done
done

for protected in main.meh mehkfile README.md .gitignore; do
	dir="$TMP/protected-$protected"
	mkdir "$dir"
	printf 'keep %s\n' "$protected" > "$dir/$protected"
	if run_meh init "$dir" >/dev/null 2>&1; then
		fail "init overwrote $protected"
	fi
	test "$(cat "$dir/$protected")" = "keep $protected" || fail "init changed $protected"
	for generated in main.meh mehkfile README.md .gitignore; do
		if [ "$generated" != "$protected" ]; then
			test ! -e "$dir/$generated" || fail "init partly scaffolded after $protected existed"
		fi
	done
done

help=$(run_meh --help)
echo "$help" | grep -q 'new' || fail "help does not list new"
echo "$help" | grep -q 'init' || fail "help does not list init"
new_help=$(run_meh new --help)
echo "$new_help" | grep -q 'module' || fail "new help does not describe module"
init_help=$(run_meh init --help)
echo "$init_help" | grep -q 'module' || fail "init help does not describe module"

echo "scaffold_test: ok"
