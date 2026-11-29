#!/bin/sh
set -eu
compiler=${1:?supply compiler}
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-packages.XXXXXX")
trap 'rm -rf "$work"' EXIT
name=example.com/acme/greet
repo="$work/repo"
app="$work/app"
mkdir -p "$repo/api" "$app" "$work/bin" "$work/host/$name"
git -C "$repo" init -q
cat > "$repo/meh.mod" <<MEH
module $name
meh v1
target darwin/arm64
target linux/arm64
docs api/guide.md
MEH
printf '%s\n' 'Release guide' > "$repo/api/guide.md"
printf '%s\n' '@mod greet' 'fn Hello() string { ret "tagged" }' > "$repo/greet.meh"
git -C "$repo" add meh.mod api/guide.md greet.meh
git -C "$repo" -c user.name=Test -c user.email=test@example.invalid commit -qm fixture
git -C "$repo" tag v1.2.3
printf '%s\n' 'Unreleased guide' > "$repo/api/guide.md"
export TMPDIR MEH_CACHE_DIR="$work/cache" MEH_MODULE_STATIC_BASE=https://release.invalid
"$compiler" dist "$repo"
cp "$repo/dist/"*.tgz "$repo/dist/manifest.json" "$work/host/$name/"
digest=$(printf '%s\n' 'Release guide' | shasum -a 256 | cut -d' ' -f1)
archivehash=$(shasum -a 256 "$repo/dist/greet-v1.2.3.tgz" | cut -d' ' -f1)
jq -e --arg d "$digest" --arg a "$archivehash" '.versions["v1.2.3"]|.sha256==$a and .documentation=={"path":"api/guide.md","sha256":$d} and .targets==["aarch64-apple-darwin","aarch64-unknown-linux-gnu"]' "$repo/dist/manifest.json" >/dev/null
export FIXTURE_HOST="$work/host" FIXTURE_REQUESTS="$work/network" REAL_GIT="$(command -v git)"
cat > "$work/bin/curl" <<'SH'
#!/bin/sh
set -eu
echo curl >> "$FIXTURE_REQUESTS"
[ "${NETWORK_DISABLED:-0}" = 0 ] || exit 1
while [ $# -gt 1 ]; do
 if [ "$1" = --output ]; then output=$2; shift; fi
 shift
done
case "$1" in https://release.invalid/*) path="$FIXTURE_HOST/${1#https://release.invalid/}";; *) exit 1;; esac
if [ -f "$path" ]; then cp "$path" "$output"; printf 200; else : > "$output"; printf 404; fi
SH
cat > "$work/bin/git" <<'SH'
#!/bin/sh
case "$1" in clone|ls-remote|fetch|pull) echo git >> "$FIXTURE_REQUESTS"; exit 1;; esac
exec "$REAL_GIT" "$@"
SH
chmod +x "$work/bin/curl" "$work/bin/git"
export PATH="$work/bin:$PATH"
printf 'module example.com/acme/app\nmeh v1\nreq %s v1\n' "$name" > "$app/meh.mod"
printf '@inc %s\nfn main() { println(greet.Hello()) }\n' "$name" > "$app/main.meh"
build() { "$compiler" build "$app" --static --stdlib "$root/stdlib" --force -o "$work/app-bin" "$@"; }
reject() { reason=$1; shift; if "$@" >"$work/log" 2>&1; then echo "expected rejection for $reason"; exit 1; fi; grep -F "$reason" "$work/log" >/dev/null || { cat "$work/log"; exit 1; }; }
build
[ "$("$work/app-bin")" = tagged ]
cp "$app/meh.lock" "$work/original.lock"; cp "$app/meh.mod" "$work/original.mod"
export MEH_CACHE_DIR="$work/consumer-cache" NETWORK_DISABLED=1
: > "$FIXTURE_REQUESTS"
reject 'not cached' build --offline
[ ! -s "$FIXTURE_REQUESTS" ]
export NETWORK_DISABLED=0
build --locked
[ -s "$FIXTURE_REQUESTS" ]
export NETWORK_DISABLED=1
: > "$FIXTURE_REQUESTS"
build --locked
build --offline
"$compiler" modules --packages --json "$app" > "$work/packages"
doc=$(jq -er --arg name "$name" --arg d "$digest" --arg a "$archivehash" '.packages[] | select(.name==$name and .version=="v1.2.3" and .origin=="release" and .compatible and .sha256==$a and .documentation.sha256==$d) | .documentation.file' "$work/packages")
[ "$(cat "$doc")" = 'Release guide' ]
"$compiler" modules --packages --json --target wasi/wasm32 "$app" | jq -e --arg name "$name" '.packages[]|select(.name==$name)|.compatible==false' >/dev/null
"$compiler" modules --packages --json --target aarch64-unknown-linux-musl "$app" | jq -e --arg name "$name" '.packages[]|select(.name==$name)|.compatible' >/dev/null
reject 'does not support target' build --offline -T darwin/x86_64
archive=$(dirname "$(dirname "$doc")")/archive.tgz
printf TAMPER >> "$archive"
reject 'checksum mismatch' build --offline
cmp "$work/original.mod" "$app/meh.mod"; cmp "$work/original.lock" "$app/meh.lock"
printf 'alias %s ../repo\n' "$name" >> "$app/meh.mod"
sed -i.bak 's/"tagged"/"override"/' "$repo/greet.meh"
build --offline
[ "$("$work/app-bin")" = override ]
"$compiler" modules --packages --json "$app" | jq -e --arg name "$name" '.packages[]|select(.name==$name)|.origin=="alias" and .version==null' >/dev/null
cmp "$work/original.lock" "$app/meh.lock"
mkdir "$app/src"
mv "$app/main.meh" "$app/src/"
cat > "$app/mehkfile" <<'MEH'
@inc mehk
fn targets() { p = mehk.Project("example.com/acme/app"); b = p.Binary("app"); b.Source("src"); mehk.AddProject(p) }
MEH
build --offline
[ "$("$work/app-bin")" = override ]
[ ! -s "$FIXTURE_REQUESTS" ]
echo 'module_packages_test: ok'
