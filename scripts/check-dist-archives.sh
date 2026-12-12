#!/bin/sh
# Validate compiler distribution archives in dist/ without running their
# cross-target binaries. Supports .tgz, .tar.gz and .zip bundles.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
dist_dir=${1:-$root/dist}
if [ ! -d "$dist_dir" ]; then
	echo "check-dist-archives: archive directory not found: $dist_dir" >&2
	exit 1
fi
dist_dir=$(CDPATH= cd -- "$dist_dir" && pwd)

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-dist-check.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "check-dist-archives: $*" >&2
	exit 1
}

require_tool()
{
	command -v "$1" >/dev/null 2>&1 || fail "required tool not found: $1"
}

list_archive()
{
	case "$1" in
		*.zip) unzip -Z -1 "$1" ;;
		*) tar -tzf "$1" ;;
	esac
}

extract_member()
{
	case "$1" in
		*.zip)
			# unzip treats member names as patterns, even when shell-quoted.
			pattern=$(printf '%s\n' "$2" | sed 's/[][?*]/\\&/g')
			unzip -p "$1" "$pattern"
			;;
		*) tar -xOzf "$1" "$2" ;;
	esac
}

for tool in file strings grep dd od; do
	require_tool "$tool"
done

archive_count=0
for archive in "$dist_dir"/*.tgz "$dist_dir"/*.tar.gz "$dist_dir"/*.zip
do
	[ -f "$archive" ] || continue
	archive_count=$((archive_count + 1))
	name=${archive##*/}

	case "$name" in
		*.tgz) extension=.tgz; require_tool tar ;;
		*.tar.gz) extension=.tar.gz; require_tool tar ;;
		*.zip) extension=.zip; require_tool unzip; require_tool sed ;;
	esac
	stem=${name%"$extension"}
	case "$stem" in
		meh-*-darwin-arm64) suffix=-darwin-arm64; target_os=darwin; target_arch=arm64 ;;
		meh-*-darwin-x86_64) suffix=-darwin-x86_64; target_os=darwin; target_arch=x86_64 ;;
		meh-*-linux-arm64) suffix=-linux-arm64; target_os=linux; target_arch=arm64 ;;
		meh-*-linux-x86_64) suffix=-linux-x86_64; target_os=linux; target_arch=x86_64 ;;
		meh-*-freebsd-arm64) suffix=-freebsd-arm64; target_os=freebsd; target_arch=arm64 ;;
		meh-*-freebsd-x86_64) suffix=-freebsd-x86_64; target_os=freebsd; target_arch=x86_64 ;;
		meh-*-windows-x86_64) suffix=-windows-x86_64; target_os=windows; target_arch=x86_64 ;;
		meh-*-darwin-aarch64|meh-*-linux-aarch64)
			[ "$extension" = .tar.gz ] || fail "unrecognised compiler archive name: $name"
			without_arch=${stem%-aarch64}
			target_os=${without_arch##*-}; target_arch=arm64; suffix=-$target_os-aarch64
			;;
		*) fail "unrecognised compiler archive name: $name" ;;
	esac
	exe=
	[ "$target_os" != windows ] || exe=.exe
	compiler=bin/mehc$exe
	version=${stem#meh-}
	version=${version%"$suffix"}
	[ -n "$version" ] || fail "archive name has no version: $name"
	case "$version" in v*|dev*) embedded_version=$version ;; *) embedded_version=v$version ;; esac

	list="$tmp/members"
	list_archive "$archive" >"$list" || fail "cannot read archive: $name"
	member_count=0
	compiler_member=
	payload_root=
	while IFS= read -r member
	do
		path=${member#./}
		case "$path" in
			/*|..|../*|*/../*|*/..) fail "unsafe archive path in $name: $member" ;;
		esac
		if [ "$extension" = .zip ] && [ "$target_os" = windows ]; then
			case "$path" in
				*\\*|*:*) fail "unsafe archive path in $name: $member" ;;
			esac
		fi
		clean=$path
		while :
		do
			case "$clean" in */) clean=${clean%/} ;; *) break ;; esac
		done
		case "$clean" in
			meh/"$compiler"|*/meh/"$compiler")
				compiler_member=$member
				payload_root=${clean%/"$compiler"}
				member_count=$((member_count + 1))
				;;
		esac
	done <"$list"
	[ "$member_count" -eq 1 ] || fail "$name must contain exactly one meh/$compiler"

	has_meh_tools=0
	has_mehdoc=0
	has_mehdep=0
	has_mehprof=0
	has_mehloc=0
	has_mehlange=0
	has_ms=0
	has_readme=0
	has_guide=0
	has_installation=0
	has_manifest=0
	while IFS= read -r member
	do
		path=${member#./}
		clean=$path
		while :
		do
			case "$clean" in */) clean=${clean%/} ;; *) break ;; esac
		done
		[ -n "$clean" ] || continue
		[ "$clean" = "." ] && continue
		case "$clean" in
			"$payload_root"|"$payload_root"/*) rel=${clean#"$payload_root"}; rel=${rel#/} ;;
			*)
				case "$payload_root/" in "$clean/"*) continue ;; esac
				fail "$name contains a path outside its Meh install: $member"
				;;
		esac
		[ -n "$rel" ] || continue
		if [ "$target_os" != windows ]; then
			case "$rel" in *.[eE][xX][eE]) fail "$name contains a Windows executable: $rel" ;; esac
		fi
		case "$rel" in
			docs|docs/README.md|docs/getting-started.md|docs/installation.md) ;;
			docs/*) fail "$name contains extracted documentation: $rel" ;;
		esac
		case "$rel" in
			bin|bin/*|lib|lib/*|docs|docs/*|stdlib|stdlib/*) ;;
			*) fail "$name contains an unexpected install path: $rel" ;;
		esac
		case "$rel" in
			bin/mehshape"$exe") fail "$name contains obsolete $rel" ;;
			bin/meh-tools"$exe") has_meh_tools=1 ;;
			bin/mehdoc"$exe") has_mehdoc=1 ;;
			bin/mehdep"$exe") has_mehdep=1 ;;
			bin/mehprof"$exe") has_mehprof=1 ;;
			bin/mehloc"$exe") has_mehloc=1 ;;
			bin/mehlange"$exe") has_mehlange=1 ;;
			bin/ms"$exe") has_ms=1 ;;
			docs/README.md) has_readme=1 ;;
			docs/getting-started.md) has_guide=1 ;;
			docs/installation.md) has_installation=1 ;;
			stdlib/json/manifest.json) has_manifest=1 ;;
		esac
	done <"$list"
	[ "$has_meh_tools" -eq 1 ] || fail "$name is missing bin/meh-tools$exe"
	[ "$has_mehdoc" -eq 1 ] || fail "$name is missing bin/mehdoc$exe"
	[ "$has_mehdep" -eq 1 ] || fail "$name is missing bin/mehdep$exe"
	[ "$has_mehprof" -eq 1 ] || fail "$name is missing bin/mehprof$exe"
	[ "$has_mehloc" -eq 1 ] || fail "$name is missing bin/mehloc$exe"
	[ "$has_mehlange" -eq 1 ] || fail "$name is missing bin/mehlange$exe"
	[ "$has_ms" -eq 1 ] || fail "$name is missing bin/ms$exe"
	[ "$has_readme" -eq 1 ] || fail "$name is missing docs/README.md"
	[ "$has_guide" -eq 1 ] || fail "$name is missing docs/getting-started.md"
	[ "$has_installation" -eq 1 ] || fail "$name is missing docs/installation.md"
	[ "$has_manifest" -eq 1 ] || fail "$name is missing stdlib/json/manifest.json"
	if [ "$extension" = .zip ]; then
		unzip -tqq "$archive" || fail "cannot verify archive: $name"
	fi

	binary="$tmp/mehc"
	extract_member "$archive" "$compiler_member" >"$binary" || fail "cannot extract mehc from $name"
	description=$(file -b "$binary")
	case "$target_os" in
		darwin) case "$description" in *Mach-O*) ;; *) fail "$name claims darwin but contains: $description" ;; esac ;;
		linux) case "$description" in *ELF*) ;; *) fail "$name claims linux but contains: $description" ;; esac ;;
		freebsd) case "$description" in *ELF*) ;; *) fail "$name claims freebsd but contains: $description" ;; esac ;;
		windows) case "$description" in *'PE32+ executable'*' x86-64'*) ;; *) fail "$name claims windows amd64 but contains: $description" ;; esac ;;
	esac
	case "$target_arch" in
		arm64) case "$description" in *arm64*|*aarch64*) ;; *) fail "$name claims arm64 but contains: $description" ;; esac ;;
		x86_64) case "$description" in *x86_64*|*x86-64*) ;; *) fail "$name claims x86_64 but contains: $description" ;; esac ;;
	esac
	strings "$binary" | grep -Fqx "$embedded_version" || fail "$name contains a mehc binary without version $embedded_version"
	if [ "$target_os" = freebsd ]; then
		case "$target_arch" in arm64) machine=183 ;; x86_64) machine=62 ;; esac
		for tool in mehc meh-tools mehdoc mehdep mehprof mehloc mehlange ms
		do
			tool_binary="$tmp/tool"
			extract_member "$archive" "$payload_root/bin/$tool" >"$tool_binary" || fail "cannot extract $tool from $name"
			magic=$(dd if="$tool_binary" bs=1 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
			[ "$magic" = 7f454c46 ] || fail "$name contains a non-ELF $tool"
			osabi=$(dd if="$tool_binary" bs=1 skip=7 count=1 2>/dev/null | od -An -tu1 | tr -d ' \n')
			[ "$osabi" = 9 ] || fail "$name contains $tool with ELF OSABI $osabi, expected FreeBSD (9)"
			actual_machine=$(dd if="$tool_binary" bs=1 skip=18 count=2 2>/dev/null | od -An -tu2 | tr -d ' \n')
			[ "$actual_machine" = "$machine" ] || fail "$name contains $tool with ELF machine $actual_machine, expected $machine"
		done
	fi
	echo "ok: $name ($embedded_version, $target_os/$target_arch)"
done

[ "$archive_count" -gt 0 ] || fail "no .tgz, .tar.gz or .zip compiler archives found in $dist_dir"
echo "checked $archive_count compiler archive(s)"
