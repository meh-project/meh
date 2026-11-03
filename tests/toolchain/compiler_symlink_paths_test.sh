#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: compiler_symlink_paths_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-compiler-symlinks.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Compiler symlink artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/source" "$tmp/bin"
printf 'fn main() int64 { ret 0 }\n' > "$tmp/source/main.meh"
ln -s source "$tmp/alias"
ln -s "$root/stdlib" "$tmp/stdlib"
ln -s "$compiler" "$tmp/bin/mehc"
export MEH_CACHE_DIR="$tmp/cache" MEH_BACKEND= CC="$tmp/no-cc" CXX="$tmp/no-cxx"
profile='(version 1)(allow default)(deny process-exec (literal "/usr/bin/realpath") (literal "/bin/realpath"))(deny file-read* (literal "/usr/bin/realpath") (literal "/bin/realpath"))'
for directory in alias source; do
 /usr/bin/sandbox-exec -p "$profile" "$tmp/bin/mehc" build "$tmp/$directory/main.meh" --stdlib "$tmp/stdlib" --runtime none --static-runtime --static-stdlib --linker mld -o "$tmp/app" > "$tmp/$directory.log" 2>&1 || { cat "$tmp/$directory.log" >&2; exit 1; }
 if [ "$directory" = alias ]; then
  "$tmp/app"
  before=$(/usr/bin/stat -f '%i:%m' "$tmp/app")
 else
  grep -q 'up to date (cached)' "$tmp/source.log"
  test "$before" = "$(/usr/bin/stat -f '%i:%m' "$tmp/app")"
 fi
done

# Discover the sibling stdlib after resolving a file symlink, independently
# of checkout roots or a globally installed copy. The unique module proves
# which root supplied the source.
mkdir -p "$tmp/installed/bin" "$tmp/entry" "$tmp/shadow" "$tmp/unrelated"
cp "$compiler" "$tmp/installed/bin/mehc"
cp -R "$root/stdlib" "$tmp/installed/stdlib"
for module in "$tmp/installed/stdlib"/*; do
 [ -d "$module" ] || continue
 printf '{"name":"grimdork.net/stdlib/%s","latest":"v0.74.0"}\n' "$(basename "$module")" > "$module/manifest.json"
done
mkdir "$tmp/installed/stdlib/linkprobe"
printf '@mod linkprobe\nfn Token() int64 { ret 42 }\n' > "$tmp/installed/stdlib/linkprobe/main.meh"
printf '{"name":"grimdork.net/stdlib/linkprobe","latest":"v0.74.0"}\n' > "$tmp/installed/stdlib/linkprobe/manifest.json"
printf '@inc linkprobe\nfn main() int64 { ret linkprobe.Token() - 42 }\n' > "$tmp/unrelated/main.meh"
ln -s ../installed/bin/mehc "$tmp/entry/mehc"
ln -s installed/bin "$tmp/directory-link"
printf 'this file must not be chosen as an executable\n' > "$tmp/shadow/mehc"
chmod 644 "$tmp/shadow/mehc"
export MEH_MODULE_CACHE="$tmp/modules"
(
 cd "$tmp/unrelated"
 for selected in "$tmp/installed/bin/mehc" "$tmp/entry/mehc" "$tmp/directory-link/mehc" ../entry/mehc; do
  /usr/bin/sandbox-exec -p "$profile" "$selected" check "$tmp/unrelated/main.meh" > "$tmp/startup.log" 2>&1 || { cat "$tmp/startup.log" >&2; exit 1; }
 done
 /usr/bin/sandbox-exec -p "$profile" env PATH="$tmp/shadow:$tmp/entry:$PATH" mehc check "$tmp/unrelated/main.meh" > "$tmp/path.log" 2>&1 || { cat "$tmp/path.log" >&2; exit 1; }
 cd "$tmp/entry"
 /usr/bin/sandbox-exec -p "$profile" ./mehc check "$tmp/unrelated/main.meh" > "$tmp/relative.log" 2>&1 || { cat "$tmp/relative.log" >&2; exit 1; }
)
printf 'Symlinked compiler/source/stdlib paths, physical cache reuse and installed stdlib discovery without external realpath passed\n'
