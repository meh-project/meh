#!/bin/sh
# Run against the actual VSIX and native server with an isolated VS Code profile.
set -eu
vsix=${1:?usage: host.sh extension.vsix mehlange mehc}
server=${2:?missing mehlange}
compiler=${3:?missing mehc}
root=$(cd "$(dirname "$0")/../../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-editor.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/src/chain" "$work/src/lib" "$work/src/.vscode"
unzip -q "$vsix" -d "$work/package"
cp "$server" "$work/bin/mehlange"
cp "$root/tests/mehlange/fixtures/match_chain.meh" "$work/src/chain/dirty.meh"
cp "$compiler" "$work/bin/mehc"
cp -R "$root/stdlib" "$work/stdlib"
version=$("$compiler" version | sed -n '1s/^mehc (//; 1s/)$//p')
for module in "$work/stdlib"/*; do
	[ -d "$module" ] || continue
	printf '{"name":"grimdork.net/stdlib/%s","latest":"%s"}\n' "$(basename "$module")" "$version" > "$module/manifest.json"
done
printf '@inc ./lib\nfn main() { println(lib.Value()) }\n' >"$work/src/main.meh"
printf '@mod lib\nfn Value() int64 { ret 1 }\n' >"$work/src/lib/api.meh"
node -e 'require("fs").writeFileSync(process.argv[1], JSON.stringify({"meh.compiler":process.argv[2],"[meh]":{"editor.formatOnSave":true,"editor.defaultFormatter":"Grimdork.meh"}}))' "$work/src/.vscode/settings.json" "$work/bin/mehc"
editor=${VSCODE_EXECUTABLE:-code}
if [ -x "/Applications/Visual Studio Code.app/Contents/MacOS/Code" ]; then
	editor=${VSCODE_EXECUTABLE:-"/Applications/Visual Studio Code.app/Contents/MacOS/Code"}
fi
"$editor" --wait --disable-extensions --user-data-dir="$work/profile" --extensions-dir="$work/extensions" \
	--disable-workspace-trust --disable-updates --skip-welcome --skip-release-notes \
	--extensionDevelopmentPath="$work/package/extension" \
	--extensionTestsPath="$root/editors/vscode/test/host.js" "$work/src"
