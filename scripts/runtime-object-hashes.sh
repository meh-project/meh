#!/usr/bin/env bash
# Retain raw runtime hashes and compare objects with only wrapper cache keys normalised.
set -euo pipefail
if [[ $# -lt 3 || $# -gt 4 ]]; then
	echo 'usage: runtime-object-hashes.sh CACHE ARCHIVER OUTPUT_PREFIX [SOURCE_CACHE]' >&2
	exit 2
fi
cache=$(CDPATH= cd -- "$1" && pwd)
ar_tool=$2
prefix=$3
source_cache=${4:-$cache}
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime-hashes.XXXXXX")
trap 'rm -rf "$work"' EXIT
(cd "$cache"; rg --files runtime-static -g '*.a' | LC_ALL=C sort) > "$prefix.runtime-archives"
if [[ $(wc -l < "$prefix.runtime-archives") -ne 1 ]]; then
	echo 'expected exactly one static runtime archive' >&2; exit 1
fi
archive=$(cat "$prefix.runtime-archives")
source="$source_cache/$(dirname "$archive")/meh_runtime_static.meh"
printf '%s\n' "$source" > "$prefix.runtime-source-path"
"$ar_tool" t "$cache/$archive" > "$prefix.runtime-members"
: > "$prefix.runtime-sha256"
: > "$prefix.runtime-normalised-sha256"
index=0
while IFS= read -r member; do
	case "$member" in __.SYMDEF|__.SYMDEF\ SORTED|/|//|/SYM64/) continue ;; esac
	index=$((index + 1))
	"$ar_tool" p "$cache/$archive" "$member" > "$work/member.o"
	digest=$(shasum -a 256 "$work/member.o")
	printf '%s\t%d\t%s\n' "$archive" "$index" "${digest%% *}" >> "$prefix.runtime-sha256"
	if [[ $index == 1 ]]; then
		perl "$script_dir/normalise-runtime-object.pl" "$work/member.o" "$source" require-source > "$work/normalised.o"
	else
		perl "$script_dir/normalise-runtime-object.pl" "$work/member.o" "$source" > "$work/normalised.o"
	fi
	digest=$(shasum -a 256 "$work/normalised.o")
	printf '%s\t%d\t%s\n' "$(basename "$archive")" "$index" "${digest%% *}" >> "$prefix.runtime-normalised-sha256"
done < "$prefix.runtime-members"
[[ $index -gt 0 ]]
