#!/bin/sh
# Resolve and validate an LLVM executable, preserving LLD's invocation name.
set -eu
name=$1
override=${2:-}
target=${3:-host}
resolve_directory()
{
	[ -d "$1" ] || return 1
	if [ -x "$1/$name" ] && [ -f "$1/$name" ]; then
		printf '%s\n' "$1/$name"
		return
	fi
	if [ -x "$1/$name.exe" ] && [ -f "$1/$name.exe" ]; then
		printf '%s\n' "$1/$name.exe"
		return
	fi
	best=""
	best_version=-1
	for candidate in "$1/$name"-[0-9]*; do
		[ -x "$candidate" ] && [ -f "$candidate" ] || continue
		version=${candidate##*/}
		version=${version#"$name"-}
		version=${version%.exe}
		case "$version" in ''|*[!0-9]*) continue ;; esac
		if [ "$version" -gt "$best_version" ]; then best=$candidate; best_version=$version; fi
	done
	if [ -n "$best" ]; then printf '%s\n' "$best"; return; fi
	return 1
}
resolve()
{
	if [ -n "$override" ]; then command -v "$override"; return; fi
	if [ -n "${MEH_LLVM_PREFIX:-}" ]; then resolve_directory "$MEH_LLVM_PREFIX/bin" && return; fi
	for root in /opt/homebrew/opt /usr/local/opt /usr/lib /usr/local/lib; do
		for directory in "$root/llvm/bin" "$root/lld/bin"; do
			resolve_directory "$directory" && return
		done
		best=""
		best_version=-1
		for package in "$root"/llvm@* "$root"/llvm-* "$root"/lld@*; do
			version=${package##*/}
			version=${version#llvm@}; version=${version#llvm-}; version=${version#lld@}
			case "$version" in ''|*[!0-9]*) continue ;; esac
			if [ "$version" -gt "$best_version" ]; then
				if candidate=$(resolve_directory "$package/bin"); then best=$candidate; best_version=$version; fi
			fi
		done
		if [ -n "$best" ]; then printf '%s\n' "$best"; return; fi
	done
	old_ifs=$IFS
	IFS=:
	for directory in $PATH; do
		IFS=$old_ifs
		resolve_directory "${directory:-.}" && return
	done
	IFS=$old_ifs
	return 1
}
reject()
{
	echo "error: missing or rejected $name '${override:-${tool:-}}' for target '$target'; install LLVM/LLD and set MEH_LLVM_PREFIX or PATH; CC/CXX must identify as Clang" >&2
	exit 1
}
tool=$(resolve) || reject
[ -x "$tool" ] && [ -f "$tool" ] || reject
driver=${tool##*/}
driver=${driver%.exe}
case "$driver" in lld|lld-[0-9]*) reject ;; esac
version=$("$tool" --version 2>&1) || reject
case "$name:$version" in
	clang*:*[Cc]lang*) ;;
	ld.lld:*LLD*GNU\ linkers*) ;;
	ld64.lld:*LLD*|lld-link:*LLD*|wasm-ld:*LLD*)
		case "$driver" in "$name"|"$name"-[0-9]*) ;; *) reject ;; esac ;;
	llvm-*:*LLVM*|opt:*LLVM*|llc:*LLVM*|dsymutil:*LLVM*) ;;
	*) reject ;;
esac
if [ "$name" = opt ] || [ "$name" = llc ]; then
	numbers=$(printf '%s\n' "$version" | sed -n 's/.*LLVM version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p' | head -n 1)
	set -- $numbers
	if [ "$#" -ne 2 ] || ! { [ "$1" -gt 23 ] || { [ "$1" -eq 23 ] && [ "$2" -ge 1 ]; }; }; then
		echo "error: $name requires LLVM 23.1 or newer (x86-64 reserve-r15 support)" >&2
		exit 1
	fi
fi
case "$tool" in /*) ;; *) tool="$(cd "$(dirname "$tool")" && pwd)/$(basename "$tool")" ;; esac
printf '%s\n' "$tool"
