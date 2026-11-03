#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
meh=${MEH:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-version.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

export MEH_CACHE_DIR="$tmp/cache"
export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"

tag=$(git -C "$root" describe --tags --exact-match 2>/dev/null || true)
dirty=$(git -C "$root" status --porcelain)
if [ -n "$tag" ] && [ -z "$dirty" ]; then
	version="$tag"
else
	nearest=$(git -C "$root" describe --tags --abbrev=0 2>/dev/null || true)
	case "$nearest" in
		v[0-9]*) version="$nearest-dirty" ;;
		*) version="dev-dirty" ;;
	esac
fi
expected="mehc ($version)"

check_version()
{
	actual=$("$1" version 2>&1) || {
		echo "version_test: $1 version failed: $actual" >&2
		exit 1
	}
	[ "$actual" = "$expected" ] || {
		echo "version_test: unexpected output from $1:" >&2
		echo "$actual" >&2
		exit 1
	}
}

check_source_version()
{
	binary=$1
	want=$2
	actual=$("$binary" version 2>&1) || {
		echo "version_test: $binary version failed: $actual" >&2
		exit 1
	}
	expected_source="mehc ($want)"
	[ "$actual" = "$expected_source" ] || {
		echo "version_test: expected $want from $binary, got:" >&2
		echo "$actual" >&2
		exit 1
	}
}

"$meh" build "$root/mehc" --stdlib "$root/stdlib" -o "$tmp/mehc" --force >/dev/null
check_version "$tmp/mehc"

prefix="$tmp/meh"
mkdir -p "$prefix/stdlib/obsolete"
printf 'obsolete\n' >"$prefix/stdlib/obsolete/source.meh"
"$tmp/mehc" install --stdlib "$root/stdlib" "$root/mehc" -o "$tmp/mehc" --prefix="$prefix" --force >/dev/null
installed="$prefix/bin/mehc"
[ -x "$installed" ] || {
	echo "version_test: installed mehc is missing" >&2
	exit 1
}
[ -f "$prefix/stdlib/os/manifest.json" ] || {
	echo "version_test: installed compiler did not publish stdlib manifests" >&2
	exit 1
}
if [ -e "$prefix/VERSION" ] || [ -e "$prefix/share/meh/VERSION" ]; then
	echo "version_test: installed compiler wrote a VERSION file" >&2
	exit 1
fi
if [ -e "$prefix/share/meh/stdlib" ]; then
	echo "version_test: installed compiler retained a filesystem stdlib" >&2
	exit 1
fi
check_version "$installed"

check_version "$installed"

# A tag changes build.Version() without changing any Meh source. Exercise that
# transition in a separate repository so the compiler artefact and mehkfile
# controller must both leave their old cache entries behind.
repo="$tmp/version-repo"
mkdir -p "$repo"
cp -R "$root/mehc" "$repo/mehc"
cp -R "$root/stdlib" "$repo/stdlib"
rm -f "$repo/mehc/mehc"
rm -f "$repo/mehc"/libmeh_runtime.* "$repo/mehc"/libmeh_std.*
rm -f "$repo/mehc/meh_runtime.h" "$repo/mehc/meh_std.h"
cat > "$repo/.gitignore" <<'EOF'
/mehc/mehc
/mehc/libmeh_runtime.*
/mehc/libmeh_std.*
/mehc/meh_runtime.h
/mehc/meh_std.h
EOF
git -C "$repo" init -q
git -C "$repo" config user.name "Meh version test"
git -C "$repo" config user.email "version-test@example.invalid"
git -C "$repo" add .
git -C "$repo" commit -qm "Create isolated source tree"
git -C "$repo" tag -a v9.8.7 -m "Old version"
echo cache-transition > "$repo/source-state"
git -C "$repo" add source-state
git -C "$repo" commit -qm "Advance beyond old version"

repo_cache="$tmp/version-cache"
MEH_CACHE_DIR="$repo_cache" \
	"$meh" build "$repo/mehc" --stdlib "$repo/stdlib" -o "$repo/mehc/mehc" --force >/dev/null
check_source_version "$repo/mehc/mehc" "v9.8.7-dirty"

case "$(uname -s)" in Darwin) suffix=dylib ;; *) suffix=so ;; esac
cp "$repo/mehc/libmeh_runtime.$suffix" "$tmp/old-runtime.$suffix"

git -C "$repo" tag -a v9.8.8 -m "New version"
touch "$repo/compiler-output"
repo_output_version="$repo/mehc/mehc"
MEH_CACHE_DIR="$repo_cache" \
	"$meh" build "$repo/mehc" --stdlib "$repo/stdlib" -o "$repo_output_version" --force >/dev/null
check_source_version "$repo_output_version" "v9.8.8"

# A compiler built at a new tag must package libraries with a compatible ABI,
# even though the compiler performing that build has the old version.
version_hello="$tmp/version-hello"
mkdir -p "$version_hello"
MEH_CACHE_DIR="$repo_cache" \
	"$repo_output_version" build "$root/examples/basics/hello.meh" --stdlib "$repo/stdlib" \
	-o "$version_hello/hello" --force >/dev/null
cp "$repo/mehc/libmeh_runtime.$suffix" "$repo/mehc/libmeh_std.$suffix" "$version_hello/"
[ "$("$version_hello/hello")" = 'Meh.' ] || {
	echo "version_test: packaged Meh libraries are incompatible with the new compiler" >&2
	exit 1
}
cp "$tmp/old-runtime.$suffix" "$version_hello/libmeh_runtime.$suffix"
[ "$("$version_hello/hello")" = 'Meh.' ] || {
	echo "version_test: older runtime with the same ABI was rejected" >&2
	exit 1
}

# A source worktree derives its external stdlib version from Git rather than a
# manifest. The v9 compiler must accept its v9 stdlib.
check_source="$tmp/version-check.meh"
printf 'fn main() {}\n' >"$check_source"
MEH_CACHE_DIR="$repo_cache" \
	"$repo_output_version" check --stdlib "$repo/stdlib" "$check_source" >/dev/null || {
		echo "version_test: tagged Git stdlib was rejected" >&2
		exit 1
	}

external_stdlib="$tmp/external-stdlib"
cp -R "$root/stdlib" "$external_stdlib"
write_manifest()
{
	printf '{\n\t"name": "grimdork.net/stdlib/runtime",\n\t"latest": "%s"\n}\n' "$1" >"$external_stdlib/runtime/manifest.json"
}
check_external_stdlib()
{
	output=$(MEH_CACHE_DIR="$repo_cache" MEH_MODULE_CACHE="$external_stdlib" \
		"$repo_output_version" doctor 2>&1) || {
			echo "version_test: external stdlib $1 was rejected" >&2
			echo "$output" >&2
			exit 1
		}
	printf '%s\n' "$output" | grep -Fq "($1, manifest)" || {
		echo "version_test: doctor did not select external stdlib $1" >&2
		echo "$output" >&2
		exit 1
	}
}

# Same-major minor/patch differences, newer major versions and v0 development
# stdlibs are compatible.
write_manifest v9.0.0
check_external_stdlib v9.0.0
write_manifest v9.999.1
check_external_stdlib v9.999.1
write_manifest v10.0.0
check_external_stdlib v10.0.0
write_manifest v0.1.0
check_external_stdlib v0.1.0

# An older stable major and malformed metadata are rejected by a stable
# compiler. A v0 development compiler deliberately bypasses missing metadata.
write_manifest v8.0.0
if MEH_CACHE_DIR="$repo_cache" \
	"$repo_output_version" check --stdlib "$external_stdlib" "$check_source" >"$tmp/older.log" 2>&1; then
	echo "version_test: older external stdlib was accepted" >&2
	exit 1
fi
grep -q 'standard library v8.0.0 is older than compiler v9.8.8' "$tmp/older.log" || {
	echo "version_test: older stdlib failure was not actionable" >&2
	cat "$tmp/older.log" >&2
	exit 1
}
rm -f "$external_stdlib/runtime/manifest.json"
if MEH_CACHE_DIR="$repo_cache" \
	"$repo_output_version" check --stdlib "$external_stdlib" "$check_source" >"$tmp/missing.log" 2>&1; then
	echo "version_test: missing external manifest was accepted" >&2
	exit 1
fi
grep -q 'manifest.json is missing' "$tmp/missing.log" || {
	echo "version_test: missing manifest failure was not actionable" >&2
	cat "$tmp/missing.log" >&2
	exit 1
}
printf '{\n' >"$external_stdlib/runtime/manifest.json"
if MEH_CACHE_DIR="$repo_cache" \
	"$repo_output_version" check --stdlib "$external_stdlib" "$check_source" >"$tmp/malformed.log" 2>&1; then
	echo "version_test: malformed external manifest was accepted" >&2
	exit 1
fi
grep -q 'manifest.json is malformed' "$tmp/malformed.log" || {
	echo "version_test: malformed manifest failure was not actionable" >&2
	cat "$tmp/malformed.log" >&2
	exit 1
}
repo_prefix="$tmp/version-prefix"
first_install=$(MEH_CACHE_DIR="$repo_cache" \
	"$meh" install --stdlib "$repo/stdlib" "$repo/mehc" --prefix="$repo_prefix" 2>&1) || {
	echo "version_test: tagged install failed: $first_install" >&2
	exit 1
}
check_source_version "$repo_prefix/bin/mehc" "v9.8.8"

# A mismatched candidate must fail before writing into an existing prefix.
cp "$repo_prefix/bin/mehc" "$tmp/installed-mehc"
cp "$repo_prefix/lib/libmeh_runtime.$suffix" "$tmp/installed-runtime.$suffix"
cp "$repo/mehc/libmeh_runtime.$suffix" "$repo/mehc/libmeh_std.$suffix"
if MEH_CACHE_DIR="$repo_cache" "$meh" install --stdlib "$repo/stdlib" \
	"$repo/mehc" -o "$repo_output_version" --prefix="$repo_prefix" >"$tmp/rejected-install.log" 2>&1; then
	echo "version_test: incompatible staged runtime was installed" >&2
	exit 1
fi
grep -Fq 'meh-bootstrap}/start.sh' "$tmp/rejected-install.log" || {
	echo "version_test: rejected install missed bootstrap recovery command" >&2
	cat "$tmp/rejected-install.log" >&2
	exit 1
}
cmp "$tmp/installed-mehc" "$repo_prefix/bin/mehc" || {
	echo "version_test: rejected install changed compiler" >&2
	exit 1
}
cmp "$tmp/installed-runtime.$suffix" "$repo_prefix/lib/libmeh_runtime.$suffix" || {
	echo "version_test: rejected install changed runtime" >&2
	exit 1
}
grep -q '"latest": "v9.8.8"' "$repo_prefix/stdlib/runtime/manifest.json" || {
	echo "version_test: installed standard-library version differs from compiler" >&2
	exit 1
}
if [ -e "$repo_prefix/VERSION" ] || [ -e "$repo_prefix/share/meh/VERSION" ]; then
	echo "version_test: tagged install wrote a VERSION file" >&2
	exit 1
fi
if [ -e "$repo_prefix/share/meh/stdlib" ]; then
	echo "version_test: tagged install retained a filesystem stdlib" >&2
	exit 1
fi

second_install=$(MEH_CACHE_DIR="$repo_cache" \
	"$meh" install --stdlib "$repo/stdlib" "$repo/mehc" --prefix="$repo_prefix" 2>&1) || {
	echo "version_test: repeated install failed: $second_install" >&2
	exit 1
}
echo "$second_install" | grep -q "BUILD $repo/mehc/mehc: up to date (cached)" || {
	echo "version_test: repeated compiler install missed its cache" >&2
	echo "$second_install" >&2
	exit 1
}
check_source_version "$repo_prefix/bin/mehc" "v9.8.8"

echo "version_test: ok"
