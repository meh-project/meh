#!/usr/bin/env bash
set -euo pipefail

compiler="${1:?usage: $0 compiler}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/unsafe.meh" <<'EOF'
@inc ../outside
fn main() {}
EOF
if  "$compiler" check "$tmp/unsafe.meh" >"$tmp/unsafe.out" 2>&1; then
	echo "security: parent-traversing @inc was accepted" >&2
	exit 1
fi
grep -Eq "unsafe @inc path|cannot escape the project" "$tmp/unsafe.out"

"$compiler" build "$root/tools/genroots/genroots.meh" \
	-o "$tmp/genroots" --force >/dev/null
if  "$tmp/genroots" \
	"$tmp/missing.pem" "$tmp/out.meh" "bad/module" RootBundle >"$tmp/genroots.out" 2>&1; then
	echo "security: invalid genroots module name was accepted" >&2
	exit 1
fi
grep -q "valid identifiers" "$tmp/genroots.out"

echo "security path checks ok"
