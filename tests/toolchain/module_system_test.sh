#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
if [ "$#" -gt 0 ]; then compiler=$1; else compiler="$root/mehc/mehc"; fi
compiler=$(CDPATH= cd -- "$(dirname -- "$compiler")" && pwd)/$(basename -- "$compiler")
tmp=$(mktemp -d /tmp/meh-modules.XXXXXX)
server_pid=
trap 'if [ -n "$server_pid" ]; then kill "$server_pid" 2>/dev/null || :; fi; rm -rf "$tmp"' EXIT HUP INT TERM
fail() { echo "module_system_test: $*" >&2; exit 1; }
hash_file() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1"; else sha256sum "$1"; fi | cut -d ' ' -f 1; }
test -x "$compiler" || fail "compiler not found"

cat > "$tmp/duplicate-inc.meh" <<'EOF'
@inc strings
@inc strings
fn main() {}
EOF
if "$compiler" check "$tmp/duplicate-inc.meh" >"$tmp/duplicate-inc.log" 2>&1; then
	fail "duplicate @inc directive accepted"
fi
grep -Fq "$tmp/duplicate-inc.meh:2:1: error: duplicate @inc 'strings'" "$tmp/duplicate-inc.log" || fail "duplicate @inc diagnostic lacks source location"

mkdir "$tmp/metadata"
printf 'mod example.com/acme/metadata\nmeh v1\n' > "$tmp/metadata/meh.mod"
printf 'fn main() { println("ok") }\n' > "$tmp/metadata/main.meh"
"$compiler" build -o "$tmp/metadata/bin" "$tmp/metadata" >"$tmp/metadata.log" 2>&1 || fail "meh.mod-only project or mod spelling"
printf 'module example.com/acme/metadata\nmeh v2\n' > "$tmp/metadata/meh.mod"
if "$compiler" build -F -o "$tmp/metadata/bin" "$tmp/metadata" >"$tmp/version.log" 2>&1; then fail "future Meh version accepted"; fi
grep -q 'requires Meh v2' "$tmp/version.log" || fail "missing Meh version error"
if "$compiler" check "$tmp/metadata" >"$tmp/check-version.log" 2>&1; then fail "check accepted future Meh version"; fi
mkdir "$tmp/scaffold"
"$compiler" init "$tmp/scaffold" example.com/acme/scaffold || fail "module scaffold"
test -f "$tmp/scaffold/meh.mod" || fail "scaffold did not create meh.mod"
sed 's/example.com\/acme\/scaffold/example.com\/acme\/other/' "$tmp/scaffold/meh.mod" > "$tmp/wrong-mod"
mv "$tmp/wrong-mod" "$tmp/scaffold/meh.mod"
if "$compiler" build "$tmp/scaffold" >"$tmp/mismatch.log" 2>&1; then fail "mehkfile identity mismatch accepted"; fi
grep -q 'disagrees with meh.mod' "$tmp/mismatch.log" || fail "missing mehkfile identity error"
mkdir "$tmp/module-only-init"
(cd "$tmp/module-only-init" && "$compiler" init example.com/acme/only) || fail "current-directory module init"
grep -q '^module example.com/acme/only$' "$tmp/module-only-init/meh.mod" || fail "current-directory init wrote wrong identity"
if [ -f "$(dirname -- "$compiler")/libmeh_std.dylib" ]; then
	mkdir -p "$tmp/isolated/bin"
	cp "$compiler" "$tmp/isolated/bin/mehc"
	cp "$(dirname -- "$compiler")/libmeh_std.dylib" "$(dirname -- "$compiler")/libmeh_runtime.dylib" "$tmp/isolated/bin/"
	if (cd "$tmp/isolated" && "$tmp/isolated/bin/mehc" dist >"$tmp/compiler-dist.log" 2>&1); then fail "compiler dist lost its legacy path"; fi
	grep -q 'distribution scripts were not found' "$tmp/compiler-dist.log" || fail "compiler dist did not reach its original handler"
fi

mkdir -p "$tmp/repos/acme/moo" "$tmp/app" "$tmp/static"
git -C "$tmp/repos/acme/moo" init -q
printf 'module example.com/acme/moo\nmeh v1\n' > "$tmp/repos/acme/moo/meh.mod"
printf '@mod moo\nfn Hello() string { ret "one" }\n' > "$tmp/repos/acme/moo/moo.meh"
git -C "$tmp/repos/acme/moo" add .
git -C "$tmp/repos/acme/moo" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/repos/acme/moo" tag v1.0.0
printf '@mod moo\nfn Hello() string { ret "two" }\n' > "$tmp/repos/acme/moo/moo.meh"
git -C "$tmp/repos/acme/moo" add .
git -C "$tmp/repos/acme/moo" -c user.name=Test -c user.email=test@example.com commit -qm second
git -C "$tmp/repos/acme/moo" tag v1.1.0
printf 'module example.com/acme/app\nmeh v1\n' > "$tmp/app/meh.mod"
printf '@inc example.com/acme/moo\nfn main() { println(moo.Hello()) }\n' > "$tmp/app/main.meh"

cat > "$tmp/cert.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = localhost
[ext]
subjectAltName = DNS:localhost
basicConstraints = CA:TRUE
keyUsage = keyCertSign,digitalSignature,keyEncipherment
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -config "$tmp/cert.cnf" >/dev/null 2>&1
cat > "$tmp/server.py" <<'EOF'
import http.server
import os
import ssl
import sys
os.chdir(sys.argv[1])
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(sys.argv[2], sys.argv[3])
server.socket = context.wrap_socket(server.socket, server_side=True)
with open(sys.argv[4], "w") as output:
    output.write(str(server.server_port))
server.serve_forever()
EOF
python3 "$tmp/server.py" "$tmp/static" "$tmp/cert.pem" "$tmp/key.pem" "$tmp/port" >"$tmp/server.log" 2>&1 &
server_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do test -s "$tmp/port" && break; sleep 0.1; done
test -s "$tmp/port" || fail "HTTPS fixture did not start"
export CURL_CA_BUNDLE="$tmp/cert.pem"
export NO_PROXY=localhost,127.0.0.1
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.file://$tmp/repos/.insteadOf"
export GIT_CONFIG_VALUE_0=https://example.com/
export MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")"
export MEH_CACHE_DIR="$tmp/cache"

"$compiler" build -o "$tmp/app/bin" "$tmp/app" >"$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; fail "Git discovery build"; }
test "$("$tmp/app/bin")" = two || fail "Git release selection"
grep -q 'req example.com/acme/moo v1' "$tmp/app/meh.mod" || fail "missing discovered requirement"
grep -q 'moo v1.1.0 sha256:' "$tmp/app/meh.lock" || fail "missing latest stable lock"
mkdir -p "$tmp/deep-app/local"
printf 'module example.com/acme/deep-app\nmeh v1\n' > "$tmp/deep-app/meh.mod"
printf '@inc ./local\nfn main() { println(local.Value()) }\n' > "$tmp/deep-app/main.meh"
printf '@mod local\n@inc example.com/acme/moo\nfn Value() string { ret moo.Hello() }\n' > "$tmp/deep-app/local/local.meh"
"$compiler" build -o "$tmp/deep-app/bin" "$tmp/deep-app" >"$tmp/deep.log" 2>&1 || { cat "$tmp/deep.log" >&2; fail "nested import discovery"; }
test "$("$tmp/deep-app/bin")" = two || fail "nested import release changed"
grep -q 'req example.com/acme/moo v1' "$tmp/deep-app/meh.mod" || fail "nested import was not discovered"
"$compiler" check "$tmp/app" >"$tmp/check.log" 2>&1 || { cat "$tmp/check.log" >&2; fail "checking a locked module"; }
MEH_MODULE_STATIC_BASE=https://localhost:1 "$compiler" build -F -o "$tmp/app/offline" "$tmp/app" >"$tmp/offline.log" 2>&1 || fail "offline cached build"
test "$("$tmp/app/offline")" = two || fail "offline release changed"
cp "$tmp/cache/modules/example.com/acme/moo/v1.1.0/moo.meh" "$tmp/cached-source"
printf '@mod moo\nfn Hello() string { ret "tampered" }\n' > "$tmp/cache/modules/example.com/acme/moo/v1.1.0/moo.meh"
if "$compiler" build -F -o "$tmp/app/tampered" "$tmp/app" >"$tmp/tampered.log" 2>&1; then fail "modified cache source accepted"; fi
grep -q 'cached release content mismatch' "$tmp/tampered.log" || fail "missing cache content error"
cp "$tmp/cached-source" "$tmp/cache/modules/example.com/acme/moo/v1.1.0/moo.meh"

sed '/^req /s/ v1$/ =v1.0.0/' "$tmp/app/meh.mod" > "$tmp/pinned"
mv "$tmp/pinned" "$tmp/app/meh.mod"
(cd "$tmp/app" && "$compiler" update) || fail "unqualified update"
grep -q 'moo =v1.0.0 sha256:' "$tmp/app/meh.lock" || fail "exact pin was ignored"
(cd "$tmp/app" && "$compiler" update example.com/acme/moo) || fail "named update"
grep -q 'moo v1.1.0 sha256:' "$tmp/app/meh.lock" || fail "named update did not advance"
grep -q 'req example.com/acme/moo v1$' "$tmp/app/meh.mod" || fail "named update kept pin"
printf 'req example.com/acme/unused v1\n' >> "$tmp/app/meh.mod"
(cd "$tmp/app" && "$compiler" tidy) || fail "tidy"
! grep -q unused "$tmp/app/meh.mod" || fail "tidy kept unused requirement"

"$compiler" dist "$tmp/repos/acme/moo" || fail "current distribution"
first=$(hash_file "$tmp/repos/acme/moo/dist/moo-v1.1.0.tgz")
"$compiler" dist "$tmp/repos/acme/moo" || fail "repeat distribution"
second=$(hash_file "$tmp/repos/acme/moo/dist/moo-v1.1.0.tgz")
test "$first" = "$second" || fail "non-deterministic archive"
"$compiler" dist -r v1.0.0 "$tmp/repos/acme/moo" || fail "historical distribution"
"$compiler" dist --all "$tmp/repos/acme/moo" || fail "complete distribution"
test -f "$tmp/repos/acme/moo/dist/moo-v1.0.0.tgz" || fail "missing historical archive"
tar -xOzf "$tmp/repos/acme/moo/dist/moo-v1.0.0.tgz" moo.meh | grep -q 'ret "one"' || fail "historical archive used current source"
tar -tzf "$tmp/repos/acme/moo/dist/moo-v1.1.0.tgz" | grep -q '^meh.mod$' || fail "release archive has no meh.mod"
"$compiler" dist -l "$tmp/repos/acme/moo" | grep -q 'v1.1.0  HEAD' || fail "release listing"

mkdir -p "$tmp/static/example.com/acme/moo"
cp "$tmp/repos/acme/moo/dist/"* "$tmp/static/example.com/acme/moo/"
MEH_CACHE_DIR="$tmp/static-cache" "$compiler" build -F -o "$tmp/app/static" "$tmp/app" >"$tmp/static.log" 2>&1 || { cat "$tmp/static.log" >&2; fail "static HTTPS build"; }
test "$("$tmp/app/static")" = two || fail "static HTTPS release changed"
python3 - "$tmp/static/example.com/acme/moo/manifest.json" <<'EOF'
import json
import sys
path = sys.argv[1]
with open(path) as source:
    manifest = json.load(source)
manifest["versions"]["v1.1.0"]["sha256"] = "0" * 64
with open(path, "w") as output:
    json.dump(manifest, output)
EOF
rm "$tmp/app/meh.lock"
if MEH_CACHE_DIR="$tmp/bad-cache" "$compiler" build -F -o "$tmp/app/bad" "$tmp/app" >"$tmp/bad.log" 2>&1; then fail "wrong archive hash accepted"; fi
grep -q 'checksum mismatch' "$tmp/bad.log" || fail "missing checksum error"
python3 - "$tmp/static/example.com/acme/moo/manifest.json" <<'EOF'
import json
import sys
path = sys.argv[1]
with open(path) as source:
    manifest = json.load(source)
manifest["name"] = "evil.example/acme/moo"
with open(path, "w") as output:
    json.dump(manifest, output)
EOF
if MEH_CACHE_DIR="$tmp/identity-cache" "$compiler" build -F -o "$tmp/app/bad" "$tmp/app" >"$tmp/identity.log" 2>&1; then fail "wrong manifest identity accepted"; fi
grep -q 'identity mismatch' "$tmp/identity.log" || fail "missing identity error"

python3 - "$tmp/static/example.com/acme/moo" <<'EOF'
import hashlib
import io
import json
import os
import sys
import tarfile

directory = sys.argv[1]
archive_path = os.path.join(directory, "moo-v1.1.0.tgz")
with tarfile.open(archive_path, "w:gz") as archive:
    data = b"outside"
    entry = tarfile.TarInfo("../escape")
    entry.size = len(data)
    archive.addfile(entry, io.BytesIO(data))
with open(archive_path, "rb") as archive:
    digest = hashlib.sha256(archive.read()).hexdigest()
manifest_path = os.path.join(directory, "manifest.json")
with open(manifest_path) as source:
    manifest = json.load(source)
manifest["name"] = "example.com/acme/moo"
manifest["versions"]["v1.1.0"]["sha256"] = digest
with open(manifest_path, "w") as output:
    json.dump(manifest, output)
EOF
if MEH_CACHE_DIR="$tmp/unsafe-cache" "$compiler" build -F -o "$tmp/app/bad" "$tmp/app" >"$tmp/unsafe.log" 2>&1; then fail "unsafe archive path accepted"; fi
grep -q 'unsafe or invalid archive' "$tmp/unsafe.log" || fail "missing unsafe archive error"

mkdir -p "$tmp/repos/acme/sheep"
git -C "$tmp/repos/acme/sheep" init -q
printf 'module example.com/acme/sheep\nmeh v1\n' > "$tmp/repos/acme/sheep/meh.mod"
printf '@mod sheep\nfn Word() string { ret "wool" }\n' > "$tmp/repos/acme/sheep/sheep.meh"
git -C "$tmp/repos/acme/sheep" add .
git -C "$tmp/repos/acme/sheep" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/repos/acme/sheep" tag v1.0.0
printf 'module example.com/acme/moo\nmeh v1\nreq example.com/acme/sheep v1\nalias example.com/acme/sheep ../unpublished\n' > "$tmp/repos/acme/moo/meh.mod"
printf '@mod moo\n@inc example.com/acme/sheep\nfn Hello() string { ret sheep.Word() }\n' > "$tmp/repos/acme/moo/moo.meh"
git -C "$tmp/repos/acme/moo" add .
git -C "$tmp/repos/acme/moo" -c user.name=Test -c user.email=test@example.com commit -qm transitive
git -C "$tmp/repos/acme/moo" tag v1.2.0
export MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")/missing"
(cd "$tmp/app" && "$compiler" update) || fail "transitive update"
grep -q 'sheep v1.0.0 sha256:' "$tmp/app/meh.lock" || fail "transitive release was not locked"
"$compiler" build -F -o "$tmp/app/transitive" "$tmp/app" >"$tmp/transitive.log" 2>&1 || { cat "$tmp/transitive.log" >&2; fail "transitive build"; }
test "$("$tmp/app/transitive")" = wool || fail "transitive import was not loaded"

mkdir "$tmp/aliasmoo"
printf 'module example.com/acme/moo\nmeh v1\nreq example.com/acme/sheep v1\n' > "$tmp/aliasmoo/meh.mod"
printf '@mod moo\nfn Hello() string { ret "alias" }\n' > "$tmp/aliasmoo/moo.meh"
printf 'alias example.com/acme/moo ../aliasmoo\n' >> "$tmp/app/meh.mod"
"$compiler" build -F -o "$tmp/app/alias" "$tmp/app" >"$tmp/alias.log" 2>&1 || { cat "$tmp/alias.log" >&2; fail "alias build"; }
test "$("$tmp/app/alias")" = alias || fail "local alias was not used"
! grep -q 'moo v1.2.0' "$tmp/app/meh.lock" || fail "local alias leaked into lock"

mkdir -p "$tmp/repos/acme/cow"
git -C "$tmp/repos/acme/cow" init -q
printf 'module example.com/acme/cow\nmeh v1\nreq example.com/acme/sheep v2\n' > "$tmp/repos/acme/cow/meh.mod"
printf '@mod cow\nfn Sound() string { ret "moo" }\n' > "$tmp/repos/acme/cow/cow.meh"
git -C "$tmp/repos/acme/cow" add .
git -C "$tmp/repos/acme/cow" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/repos/acme/cow" tag v1.0.0
printf '@inc example.com/acme/cow\n' >> "$tmp/app/main.meh"
if "$compiler" build -F -o "$tmp/app/conflict" "$tmp/app" >"$tmp/conflict.log" 2>&1; then fail "incompatible majors accepted"; fi
grep -q 'incompatible requirements' "$tmp/conflict.log" || fail "missing major conflict error"

printf 'fn Other() {}\n' > "$tmp/repos/acme/moo/other.meh"
git -C "$tmp/repos/acme/moo" add other.meh
git -C "$tmp/repos/acme/moo" -c user.name=Test -c user.email=test@example.com commit -qm untagged
if "$compiler" dist "$tmp/repos/acme/moo" >"$tmp/untagged.log" 2>&1; then fail "untagged HEAD packaged"; fi
grep -q 'HEAD is not a release' "$tmp/untagged.log" || fail "missing untagged HEAD error"

mkdir -p "$tmp/repos/acme/repo/media/png" "$tmp/nested-app"
git -C "$tmp/repos/acme/repo" init -q
printf 'module example.com/acme/repo/media/png\nmeh v1\n' > "$tmp/repos/acme/repo/media/png/meh.mod"
printf '@mod png\nfn Label() string { ret "nested" }\n' > "$tmp/repos/acme/repo/media/png/png.meh"
git -C "$tmp/repos/acme/repo" add .
git -C "$tmp/repos/acme/repo" -c user.name=Test -c user.email=test@example.com commit -qm nested
git -C "$tmp/repos/acme/repo" tag v1.0.0
"$compiler" dist "$tmp/repos/acme/repo/media/png" || fail "nested module distribution"
mkdir -p "$tmp/static/example.com/acme/repo/media/png"
cp "$tmp/repos/acme/repo/media/png/dist/"* "$tmp/static/example.com/acme/repo/media/png/"
printf 'module example.com/acme/nested-app\nmeh v1\nreq example.com/acme/repo/media/png v1\n' > "$tmp/nested-app/meh.mod"
printf '@inc example.com/acme/repo/media/png\nfn main() { println(png.Label()) }\n' > "$tmp/nested-app/main.meh"
MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")" MEH_CACHE_DIR="$tmp/nested-cache" "$compiler" build -o "$tmp/nested-app/bin" "$tmp/nested-app" >"$tmp/nested.log" 2>&1 || { cat "$tmp/nested.log" >&2; fail "nested static module build"; }
test "$("$tmp/nested-app/bin")" = nested || fail "nested module was not loaded"

mkdir -p "$tmp/ipmodule" "$tmp/ip-app" "$tmp/static/127.0.0.1/acme/ipmodule"
git -C "$tmp/ipmodule" init -q
printf 'module 127.0.0.1/acme/ipmodule\nmeh v1\n' > "$tmp/ipmodule/meh.mod"
printf '@mod ipmodule\nfn Label() string { ret "numeric host" }\n' > "$tmp/ipmodule/ipmodule.meh"
git -C "$tmp/ipmodule" add .
git -C "$tmp/ipmodule" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/ipmodule" tag v1.0.0
"$compiler" dist "$tmp/ipmodule" || fail "numeric-host distribution"
cp "$tmp/ipmodule/dist/"* "$tmp/static/127.0.0.1/acme/ipmodule/"
printf 'module example.com/acme/ip-app\nmeh v1\nreq 127.0.0.1/acme/ipmodule v1\n' > "$tmp/ip-app/meh.mod"
printf '@inc 127.0.0.1/acme/ipmodule\nfn main() { println(ipmodule.Label()) }\n' > "$tmp/ip-app/main.meh"
MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")" MEH_CACHE_DIR="$tmp/ip-cache" "$compiler" build -o "$tmp/ip-app/bin" "$tmp/ip-app" >"$tmp/ip.log" 2>&1 || { cat "$tmp/ip.log" >&2; fail "numeric-host import"; }
test "$("$tmp/ip-app/bin")" = 'numeric host' || fail "numeric-host module was not loaded"

mkdir -p "$tmp/repos/acme/beta" "$tmp/beta-app"
git -C "$tmp/repos/acme/beta" init -q
printf 'module example.com/acme/beta\nmeh v1\n' > "$tmp/repos/acme/beta/meh.mod"
printf '@mod beta\nfn Value() string { ret "stable" }\n' > "$tmp/repos/acme/beta/beta.meh"
git -C "$tmp/repos/acme/beta" add .
git -C "$tmp/repos/acme/beta" -c user.name=Test -c user.email=test@example.com commit -qm stable
git -C "$tmp/repos/acme/beta" tag v1.0.0
printf '@mod beta\nfn Value() string { ret "preview" }\n' > "$tmp/repos/acme/beta/beta.meh"
git -C "$tmp/repos/acme/beta" add beta.meh
git -C "$tmp/repos/acme/beta" -c user.name=Test -c user.email=test@example.com commit -qm preview
git -C "$tmp/repos/acme/beta" tag v1.1.0-beta.1
printf 'module example.com/acme/beta-app\nmeh v1\nreq example.com/acme/beta v1\n' > "$tmp/beta-app/meh.mod"
printf '@inc example.com/acme/beta\nfn main() { println(beta.Value()) }\n' > "$tmp/beta-app/main.meh"
MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")/missing" MEH_CACHE_DIR="$tmp/beta-cache" "$compiler" build -o "$tmp/beta-app/bin" "$tmp/beta-app" >"$tmp/beta.log" 2>&1 || { cat "$tmp/beta.log" >&2; fail "stable prerelease selection"; }
test "$("$tmp/beta-app/bin")" = stable || fail "prerelease selected automatically"
sed 's/beta v1$/beta =v1.1.0-beta.1/' "$tmp/beta-app/meh.mod" > "$tmp/beta-pin"
mv "$tmp/beta-pin" "$tmp/beta-app/meh.mod"
MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")/missing" MEH_CACHE_DIR="$tmp/beta-cache" "$compiler" build -F -o "$tmp/beta-app/bin" "$tmp/beta-app" >"$tmp/beta.log" 2>&1 || { cat "$tmp/beta.log" >&2; fail "explicit prerelease selection"; }
test "$("$tmp/beta-app/bin")" = preview || fail "explicit prerelease was not selected"
grep -q 'beta =v1.1.0-beta.1 sha256:' "$tmp/beta-app/meh.lock" || fail "prerelease pin was not locked"

for name in alpha old selector; do
	mkdir -p "$tmp/repos/acme/$name"
	git -C "$tmp/repos/acme/$name" init -q
done
printf 'module example.com/acme/old\nmeh v1\n' > "$tmp/repos/acme/old/meh.mod"
printf '@mod old\nfn Value() string { ret "old" }\n' > "$tmp/repos/acme/old/old.meh"
git -C "$tmp/repos/acme/old" add .
git -C "$tmp/repos/acme/old" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/repos/acme/old" tag v1.0.0
printf 'module example.com/acme/alpha\nmeh v1\nreq example.com/acme/old v1\n' > "$tmp/repos/acme/alpha/meh.mod"
printf '@mod alpha\nfn Value() string { ret "alpha" }\n' > "$tmp/repos/acme/alpha/alpha.meh"
git -C "$tmp/repos/acme/alpha" add .
git -C "$tmp/repos/acme/alpha" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/repos/acme/alpha" tag v1.0.0
printf 'module example.com/acme/alpha\nmeh v1\n' > "$tmp/repos/acme/alpha/meh.mod"
git -C "$tmp/repos/acme/alpha" add meh.mod
git -C "$tmp/repos/acme/alpha" -c user.name=Test -c user.email=test@example.com commit -qm second
git -C "$tmp/repos/acme/alpha" tag v1.1.0
printf 'module example.com/acme/selector\nmeh v1\nreq example.com/acme/alpha v1.1\n' > "$tmp/repos/acme/selector/meh.mod"
printf '@mod selector\nfn Distinct() string { ret "selector" }\n' > "$tmp/repos/acme/selector/selector.meh"
git -C "$tmp/repos/acme/selector" add .
git -C "$tmp/repos/acme/selector" -c user.name=Test -c user.email=test@example.com commit -qm first
git -C "$tmp/repos/acme/selector" tag v1.0.0
"$compiler" dist -r v1.0.0 "$tmp/repos/acme/alpha" || fail "older release distribution"
old_hash=$(hash_file "$tmp/repos/acme/alpha/dist/alpha-v1.0.0.tgz")
mkdir "$tmp/converge-app"
printf 'module example.com/acme/converge-app\nmeh v1\nreq example.com/acme/alpha v1\nreq example.com/acme/selector v1\n' > "$tmp/converge-app/meh.mod"
printf 'example.com/acme/alpha v1.0.0 sha256:%s\n' "$old_hash" > "$tmp/converge-app/meh.lock"
printf '@inc example.com/acme/alpha\n@inc example.com/acme/selector\nfn main() { println(alpha.Value()) }\n' > "$tmp/converge-app/main.meh"
MEH_MODULE_STATIC_BASE="https://localhost:$(cat "$tmp/port")/missing" MEH_CACHE_DIR="$tmp/converge-cache" "$compiler" build -o "$tmp/converge-app/bin" "$tmp/converge-app" >"$tmp/converge.log" 2>&1 || { cat "$tmp/converge.log" >&2; fail "converging graph"; }
grep -q 'alpha v1.1.0 sha256:' "$tmp/converge-app/meh.lock" || fail "transitive minimum did not advance locked release"
! grep -q 'example.com/acme/old ' "$tmp/converge-app/meh.lock" || fail "obsolete transitive edge stayed in lock"

# Offline checking must neither contact discovery nor create verification files.
cat > "$tmp/snapshot.py" <<'PYTHON'
import os, sys
from pathlib import Path
root = Path(sys.argv[1])
for path in sorted([root, *root.rglob('*')]):
    info = path.lstat()
    print(path.relative_to(root), info.st_ino, info.st_mode, info.st_size,
          info.st_mtime_ns, info.st_ctime_ns)
PYTHON
python3 "$tmp/snapshot.py" "$tmp/nested-cache" > "$tmp/cache-before"
MEH_MODULE_STATIC_BASE=https://localhost:1 MEH_CACHE_DIR="$tmp/nested-cache" "$compiler" check "$tmp/nested-app" >"$tmp/readonly.log" 2>&1 || { cat "$tmp/readonly.log" >&2; fail "read-only nested cache check"; }
python3 "$tmp/snapshot.py" "$tmp/nested-cache" > "$tmp/cache-after"
cmp "$tmp/cache-before" "$tmp/cache-after" || fail "check wrote to module cache"

cp "$tmp/nested-app/meh.mod" "$tmp/nested-original"
sed 's/png v1/png v2/' "$tmp/nested-original" > "$tmp/nested-app/meh.mod"
if MEH_CACHE_DIR="$tmp/nested-cache" "$compiler" check "$tmp/nested-app" >"$tmp/stale-lock.log" 2>&1; then fail "check accepted incompatible lock"; fi
cp "$tmp/nested-original" "$tmp/nested-app/meh.mod"
cache_tree="$tmp/nested-cache/modules/example.com/acme/repo/media/png/v1.0.0"
printf 'extra\n' > "$cache_tree/extra.txt"
if MEH_CACHE_DIR="$tmp/nested-cache" "$compiler" check "$tmp/nested-app" >"$tmp/extra-cache.log" 2>&1; then fail "check accepted extra cached file"; fi
rm "$cache_tree/extra.txt"
mv "$cache_tree/png.meh" "$tmp/png-source"
if MEH_CACHE_DIR="$tmp/nested-cache" "$compiler" check "$tmp/nested-app" >"$tmp/missing-cache.log" 2>&1; then fail "check accepted missing cached file"; fi
ln -s "$tmp/png-source" "$cache_tree/png.meh"
if MEH_CACHE_DIR="$tmp/nested-cache" "$compiler" check "$tmp/nested-app" >"$tmp/unsafe-cache.log" 2>&1; then fail "check accepted cached symlink"; fi
rm "$cache_tree/png.meh"
mv "$tmp/png-source" "$cache_tree/png.meh"

mkdir -p "$tmp/alias-only" "$tmp/local-one" "$tmp/local-two"
printf 'module example.com/local/root\nmeh v1\nalias example.com/local/one ../local-one\nalias example.com/local/two ../local-two\n' > "$tmp/alias-only/meh.mod"
printf '@inc example.com/local/one\nfn main() { println(one.Value()) }\n' > "$tmp/alias-only/main.meh"
printf 'module example.com/local/one\nmeh v1\n' > "$tmp/local-one/meh.mod"
printf '@mod one\n@inc example.com/local/two\nfn Value() string { ret two.Value() }\n' > "$tmp/local-one/one.meh"
printf 'module example.com/local/two\nmeh v1\n' > "$tmp/local-two/meh.mod"
printf '@mod two\nfn Value() string { ret "aliases" }\n' > "$tmp/local-two/two.meh"
MEH_MODULE_STATIC_BASE=https://localhost:1 "$compiler" build -o "$tmp/alias-only/bin" "$tmp/alias-only" >"$tmp/alias-only.log" 2>&1 || { cat "$tmp/alias-only.log" >&2; fail "alias-only transitive import"; }
test "$("$tmp/alias-only/bin")" = aliases || fail "alias-only execution"
! grep -q '^req ' "$tmp/alias-only/meh.mod" || fail "invented alias requirement"
test ! -s "$tmp/alias-only/meh.lock" || fail "invented alias lock"
"$compiler" check "$tmp/alias-only" >"$tmp/alias-only-check.log" 2>&1 || fail "alias-only check"
printf 'module example.com/local/two\nmeh v999\n' > "$tmp/local-two/meh.mod"
if "$compiler" check "$tmp/alias-only" >"$tmp/alias-version.log" 2>&1; then fail "transitive alias compiler requirement ignored"; fi

mkdir "$tmp/newline"
printf 'module example.com/acme/newline\nmeh v1\n# retained comment' > "$tmp/newline/meh.mod"
printf '@inc example.com/acme/moo\nfn main() { println(moo.Hello()) }\n' > "$tmp/newline/main.meh"
"$compiler" build -o "$tmp/newline/bin" "$tmp/newline" >"$tmp/newline.log" 2>&1 || fail "no-final-newline discovery"
grep -qx '# retained comment' "$tmp/newline/meh.mod" || fail "manifest comment lost"
"$compiler" check "$tmp/newline" >"$tmp/newline-check.log" 2>&1 || fail "discovery corrupted manifest"

mkdir "$tmp/newline/meh.mod.pending"
printf 'retained backup\n' > "$tmp/newline/meh.mod.pending/0.old"
if "$compiler" check "$tmp/newline" >"$tmp/interrupted.log" 2>&1; then fail "interrupted metadata accepted"; fi
grep -q 'interrupted' "$tmp/interrupted.log" || fail "missing recovery diagnostic"
test -f "$tmp/newline/meh.mod.pending/0.old" || fail "recovery backup removed"
rm -r "$tmp/newline/meh.mod.pending"

if [ "$(uname -s)" = Darwin ]; then
 mkdir "$tmp/rollback"
 printf 'module example.com/acme/rollback\nmeh v1\n' > "$tmp/rollback/meh.mod"
 cp "$tmp/newline/main.meh" "$tmp/rollback/main.meh"
 cp "$tmp/rollback/meh.mod" "$tmp/rollback-original"
 : > "$tmp/rollback/meh.lock"
 chflags uchg "$tmp/rollback/meh.lock"
 if "$compiler" build -o "$tmp/rollback/bin" "$tmp/rollback" >"$tmp/rollback.log" 2>&1; then
  chflags nouchg "$tmp/rollback/meh.lock"
  fail "immutable lock publication succeeded"
 fi
 chflags nouchg "$tmp/rollback/meh.lock"
 cmp "$tmp/rollback-original" "$tmp/rollback/meh.mod" || fail "metadata rollback changed manifest"
 test ! -s "$tmp/rollback/meh.lock" || fail "metadata rollback changed lock"
 test ! -e "$tmp/rollback/meh.mod.pending" || fail "successful rollback retained marker"
fi

mkdir -p "$tmp/dist-failure"
cp -R "$tmp/repos/acme/beta/." "$tmp/dist-failure/"
mkdir -p "$tmp/dist-failure/dist/manifest.json"
if "$compiler" dist "$tmp/dist-failure" >"$tmp/dist-failure.log" 2>&1; then fail "invalid manifest destination accepted"; fi
test ! -e "$tmp/dist-failure/dist/beta-v1.1.0-beta.1.tgz" || fail "failed distribution published archive"
test ! -e "$tmp/dist-failure/dist/manifest.json.tmp" || fail "failed distribution left temporary manifest"

echo "module_system_test: ok"
