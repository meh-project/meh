#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
package_root=$(basename "$root")
seed=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-package-layout.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "package_layout_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/seed-cache" "$seed" build "$root/mehc" \
		--stdlib "$root/stdlib" -o "$tmp/mehc-seed" --force >"$tmp/stage2.log" 2>&1 || {
	cat "$tmp/stage2.log" >&2
	fail "could not build a fresh self-hosted compiler"
}
MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc-seed" build "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/mehc" --force >"$tmp/self-build.log" 2>&1 || {
	cat "$tmp/self-build.log" >&2
	fail "could not build a compiler with shared libraries"
}

run_mehc()
{
	command=$1
	shift
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB -u MEH_PREFIX -u MEHK_PREFIX \
		MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" "$command" --stdlib "$root/stdlib" "$@"
}

mkdir "$tmp/home"
HOME="$tmp/home" run_mehc install --force "$root" >"$tmp/install.log" 2>&1 || {
	cat "$tmp/install.log" >&2
	fail "default Meh installation failed"
}
installed="$tmp/home/.local/meh"
[ -x "$installed/bin/mehc" ] || fail "default install missed mehc"
[ -x "$installed/bin/mld" ] || fail "default install missed mld"
[ -x "$installed/bin/mob" ] || fail "default install missed mob"
[ -x "$installed/bin/mehloc" ] || fail "default install missed mehloc"
"$installed/bin/mld" --help >"$tmp/installed-mld-help.log" 2>&1 || fail "installed mld does not execute"
"$installed/bin/mob" --help >"$tmp/installed-mob-help.log" 2>&1 || fail "installed mob does not execute"
"$installed/bin/mehloc" "$root/tests/toolchain/fixture.meh" >"$tmp/installed-mehloc.log" 2>&1 ||
	fail "installed mehloc could not count the fixture"
grep -q '^Meh ' "$tmp/installed-mehloc.log" || fail "installed mehloc missed the fixture totals"
[ -f "$installed/docs/README.md" ] || fail "default install misplaced README"
[ -f "$installed/docs/getting-started.md" ] || fail "default install misplaced documentation"
[ -f "$installed/docs/installation.md" ] || fail "default install omitted installation guide"
[ "$(find "$installed/docs" -type f | wc -l | tr -d ' ')" = 3 ] || fail "default install included extracted documentation"
cmp "$root/docs/README.md" "$installed/docs/README.md" || fail "default install replaced distribution README"
[ -d "$installed/stdlib" ] || fail "default install missed stdlib"
printf '%s\n' '@inc os' 'fn main() { println("installed") }' >"$tmp/installed-check.meh"
(cd "$tmp" && env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	"$installed/bin/mehc" check --stdlib "$installed/stdlib" installed-check.meh >"$tmp/installed-check.log" 2>&1) \
	|| { cat "$tmp/installed-check.log" >&2; fail "installed compiler could not load its sibling stdlib"; }

generic="$tmp/generic"
mkdir "$generic" "$tmp/generic-home"
printf '%s\n' \
	'@inc mehk' \
	'' \
	'fn targets()' \
	'{' \
	'	p = mehk.Project("example.invalid/generic")' \
	'	b = p.Binary("generic")' \
	'	b.Source("main.meh")' \
	'	p.Document("README.md")' \
	'	p.Asset("assets")' \
	'	p.Script("scripts/helper.meh")' \
	'	mehk.AddProject(p)' \
	'}' >"$generic/mehkfile"
printf '%s\n' 'fn main() { println("generic") }' >"$generic/main.meh"
printf '%s\n' '# generic' >"$generic/README.md"
mkdir "$generic/assets" "$generic/scripts"
printf '%s\n' 'asset' >"$generic/assets/data.txt"
printf '%s\n' '// helper' >"$generic/scripts/helper.meh"
HOME="$tmp/generic-home" run_mehc install --force "$generic" >"$tmp/generic-install.log" 2>&1 || {
	cat "$tmp/generic-install.log" >&2
	fail "default generic installation failed"
}
[ -x "$tmp/generic-home/.local/bin/generic" ] || fail "default generic install escaped the local prefix"
[ -f "$tmp/generic-home/.local/share/generic/docs/README.md" ] || fail "generic install misplaced documentation"
[ -f "$tmp/generic-home/.local/share/generic/assets/data.txt" ] || fail "generic install misplaced assets"
[ -f "$tmp/generic-home/.local/share/generic/scripts/helper.meh" ] || fail "generic install duplicated scripts"

check_archive()
{
	archive=$1
	list="$tmp/$(basename "$archive").list"
	tar -tzf "$archive" >"$list" || fail "could not list $archive"
	grep -Fqx "$package_root/bin/mehc" "$list" || fail "$archive missed mehc"
	grep -Fqx "$package_root/bin/mld" "$list" || fail "$archive missed mld"
	grep -Fqx "$package_root/bin/mob" "$list" || fail "$archive missed mob"
	grep -Fqx "$package_root/bin/mehloc" "$list" || fail "$archive missed mehloc"
	grep -Fqx "$package_root/docs/getting-started.md" "$list" || fail "$archive misplaced documentation"
	grep -Fqx "$package_root/docs/README.md" "$list" || fail "$archive misplaced README"
	grep -Fqx "$package_root/docs/installation.md" "$list" || fail "$archive omitted installation guide"
	[ "$(grep -Ec "/docs/[^/]+[.]md$" "$list")" = 3 ] || fail "$archive included extracted documents"
	if grep -Eq '/docs/(reference|tutorial|releases|audits)(/|$)' "$list"; then fail "$archive included extracted directories"; fi
	grep -Fqx "$package_root/stdlib/json/manifest.json" "$list" || fail "$archive missed stdlib manifests"
	grep -Fqx "$package_root/lib/libmeh_runtime.$suffix" "$list" || fail "$archive missed shared runtime"
	grep -Fqx "$package_root/lib/libmeh_std.$suffix" "$list" || fail "$archive missed shared standard library"
	if grep -Eq "^$package_root/(share|scripts)/" "$list"; then fail "$archive unexpectedly contains compiler-specific directories"; fi
	if grep -Fqx "$package_root/README.md" "$list"; then fail "$archive retained a root README"; fi
	if [ "${2:-native}" = native ]; then
		extracted="$tmp/extracted-$(basename "$archive")"
		mkdir -p "$extracted"
		tar -xzf "$archive" -C "$extracted"
		[ -x "$extracted/$package_root/bin/mehc" ] || fail "packaged compiler is not executable"
		[ ! -x "$extracted/$package_root/docs/README.md" ] || fail "ordinary documentation became executable"
		"$extracted/$package_root/bin/mehc" version >"$tmp/extracted-version.log" 2>&1 || fail "extracted compiler does not execute"
		"$extracted/$package_root/bin/mld" --help >"$tmp/extracted-mld-help.log" 2>&1 || fail "extracted mld does not execute"
		"$extracted/$package_root/bin/mob" --help >"$tmp/extracted-mob-help.log" 2>&1 || fail "extracted mob does not execute"
		"$extracted/$package_root/bin/mehloc" --help >"$tmp/extracted-mehloc-help.log" 2>&1 || fail "extracted mehloc does not execute"
	fi
}

default_archive="$tmp/default.tar.gz"
case "$(uname -s)" in Darwin) suffix=dylib ;; *) suffix=so ;; esac
run_mehc package --force -o "$default_archive" "$root" >"$tmp/default-package.log" 2>&1 || {
	cat "$tmp/default-package.log" >&2
	fail "default package failed"
}
check_archive "$default_archive"

# Exercise the release archive checker against the real native payload.
mkdir "$tmp/archive-check"
version=$("$tmp/mehc" version | sed -n 's/^mehc (\(.*\))$/\1/p')
case "$(uname -s)" in Darwin) archive_os=darwin ;; *) archive_os=linux ;; esac
case "$(uname -m)" in arm64|aarch64) archive_arch=arm64 ;; *) archive_arch=x86_64 ;; esac
cp "$default_archive" "$tmp/archive-check/meh-$version-$archive_os-$archive_arch.tgz"
"$root/scripts/check-dist-archives.sh" "$tmp/archive-check" || fail "release archive validation failed"

custom_archive="$tmp/custom.tar.gz"
run_mehc package --force --prefix /opt/meh -o "$custom_archive" "$root" >"$tmp/custom-package.log" 2>&1 || {
	cat "$tmp/custom-package.log" >&2
	fail "custom-prefix package failed"
}
check_archive "$custom_archive"

# Distribution commands from the compiler source directory include the tools;
# its build plan remains single-target for ordinary self-builds using -o.
compiler_prefix="$tmp/compiler-prefix"
run_mehc install --force --prefix "$compiler_prefix" "$root/mehc" >"$tmp/compiler-install.log" 2>&1 || {
	cat "$tmp/compiler-install.log" >&2
	fail "compiler-directory install failed"
}
[ -x "$compiler_prefix/bin/mld" ] || fail "compiler-directory install missed mld"
[ -x "$compiler_prefix/bin/mob" ] || fail "compiler-directory install missed mob"
[ -x "$compiler_prefix/bin/mehloc" ] || fail "compiler-directory install missed mehloc"
"$compiler_prefix/bin/mld" --help >"$tmp/compiler-mld-help.log" 2>&1 || fail "compiler-directory mld does not execute"
"$compiler_prefix/bin/mob" --help >"$tmp/compiler-mob-help.log" 2>&1 || fail "compiler-directory mob does not execute"
"$compiler_prefix/bin/mehloc" --help >"$tmp/compiler-mehloc-help.log" 2>&1 || fail "compiler-directory mehloc does not execute"
compiler_archive="$tmp/compiler-directory.tar.gz"
run_mehc package --force -o "$compiler_archive" "$root/mehc" >"$tmp/compiler-package.log" 2>&1 || {
	cat "$tmp/compiler-package.log" >&2
	fail "compiler-directory package failed"
}
check_archive "$compiler_archive"

for arch in arm64 x86_64
do
	case $arch in
	arm64) sysroot=${MEH_FREEBSD_ARM64_SYSROOT:-}; sysroot_var=MEH_FREEBSD_ARM64_SYSROOT; machine=183 ;;
	x86_64) sysroot=${MEH_FREEBSD_AMD64_SYSROOT:-}; sysroot_var=MEH_FREEBSD_AMD64_SYSROOT; machine=62 ;;
	esac
	if [ -z "$sysroot" ]; then
		echo "package_layout_test: FreeBSD $arch archive check skipped (set $sysroot_var)"
		continue
	fi
	[ -f "$sysroot/usr/lib/crt1.o" ] || fail "FreeBSD $arch sysroot lacks crt1.o: $sysroot"
	archive="$tmp/freebsd-$arch.tar.gz"
	run_mehc package --force -T "freebsd/$arch" --sysroot "$sysroot" -o "$archive" "$root" >"$tmp/freebsd-$arch.log" 2>&1 || {
		cat "$tmp/freebsd-$arch.log" >&2
		fail "FreeBSD $arch package failed"
	}
	suffix=so check_archive "$archive" cross
	reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf)
	for image in bin/mehc bin/mehshape bin/meh-tools bin/mld bin/mob bin/mehloc lib/libmeh_runtime.so lib/libmeh_std.so
	do
		member="$package_root/$image"
		extracted="$tmp/freebsd-$arch-${image##*/}"
		tar -xOzf "$archive" "$member" >"$extracted" || fail "could not extract $member from $archive"
		magic=$(dd if="$extracted" bs=1 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
		[ "$magic" = 7f454c46 ] || fail "$member in $archive is not ELF"
		osabi=$(dd if="$extracted" bs=1 skip=7 count=1 2>/dev/null | od -An -tu1 | tr -d ' \n')
		[ "$osabi" = 9 ] || fail "$member in $archive has ELF OSABI $osabi, expected 9 (FreeBSD)"
		actual_machine=$(dd if="$extracted" bs=1 skip=18 count=2 2>/dev/null | od -An -tu2 | tr -d ' \n')
		[ "$actual_machine" = "$machine" ] || fail "$member in $archive has ELF machine $actual_machine, expected $machine"
		"$reader" -d "$extracted" >"$tmp/dynamic"
		if grep -E '\((RUNPATH|RPATH)\)' "$tmp/dynamic" | grep -Eq '(\[|:)/'; then fail "$member has an absolute library search path"; fi
		case $image in
		lib/*)
			grep -F '(SONAME)' "$tmp/dynamic" | grep -Fq "[${image##*/}]" || fail "$member has the wrong SONAME"
			if grep -q 'TEXTREL' "$tmp/dynamic"; then fail "$member has text relocations"; fi
			;;
		bin/*)
			grep -E '\((RUNPATH|RPATH)\)' "$tmp/dynamic" | grep -Eq '\[\$ORIGIN/\.\./lib(:|\])' || fail "$member does not prefer the packaged libraries"
			grep -F '(NEEDED)' "$tmp/dynamic" | grep -Fq '[libmeh_std.so]' || fail "$member does not link the shared stdlib"
			;;
		esac
		if [ "$image" != lib/libmeh_runtime.so ]; then
			grep -F '(NEEDED)' "$tmp/dynamic" | grep -Fq '[libmeh_runtime.so]' || fail "$member does not link the shared runtime"
		fi
	done
done

echo "package_layout_test: ok"
