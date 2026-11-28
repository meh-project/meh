#!/usr/bin/env bash
set -euo pipefail

if (( $# < 1 || $# > 2 )); then
	echo "usage: $0 profile [binary]" >&2
	exit 2
fi
profile=$1
binary=${2:-}
[[ -r $profile ]] || { echo "profile not readable: $profile" >&2; exit 1; }
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
symbolizer=$(command -v llvm-symbolizer || sh "$scripts/llvm-tool.sh" llvm-symbolizer 2>/dev/null || true)
tmp=$(mktemp "${TMPDIR:-/tmp}/meh-profile.XXXXXX")
trap 'rm -f "$tmp" "$tmp.images" "$tmp.stacks"' EXIT HUP INT TERM

awk '$1 == "image" { if (NF >= 4) print $2 "\t" $3 "\t" substr($0, index($0, $4)); else if (NF >= 3) print "0\t" $2 "\t" substr($0, index($0, $3)) }' "$profile" >"$tmp.images"
awk '$1 == "sample" { s=""; for (i=2; i<=NF; ++i) s=s (i==2 ? "" : ";") $i; if (s != "") c[s]++ } END { for (s in c) print c[s] "\t" s }' "$profile" | sort -rn >"$tmp.stacks"

samples=$(awk '$1 == "samples" { print $2; exit }' "$profile"); samples=${samples:-0}
dropped=$(awk '$1 == "dropped" { print $2; exit }' "$profile"); dropped=${dropped:-0}
version=$(awk 'NR == 1 { print $2; exit }' "$profile"); version=${version:-1}

resolve() {
	local token=$1 index offset image base path name address image_name binary_name
	if [[ $token == unresolved:* ]]; then printf '<unresolved:%s>' "${token#unresolved:}"; return; fi
	if [[ $token != *:* ]]; then
		path=$binary
		[[ -n $path ]] || path=$(awk -F '\t' 'NR == 1 { print $3 }' "$tmp.images")
		if [[ -n $path ]] && command -v addr2line >/dev/null 2>&1; then
			name=$(addr2line -f -C -e "$path" "0x$token" 2>/dev/null | sed -n '1p' || true)
			[[ -n $name && $name != '??' ]] && { printf '%s' "$name"; return; }
		fi
		printf '<unresolved:%s>' "$token"; return
	fi
	index=${token%%:*}; offset=${token#*:}
	image=$(awk -F '\t' -v i="$index" '$1 == i { print; exit }' "$tmp.images")
	if [[ -z $image ]]; then printf '<unresolved:%s>' "$token"; return; fi
	base=$(printf '%s\n' "$image" | cut -f2); path=$(printf '%s\n' "$image" | cut -f3-)
	if [[ ! -r $path && -r $binary && $path == *\\* ]]; then
		# A copied PE image can be supplied by its host path.
		image_name=$(printf '%s' "${path##*\\}" | tr '[:upper:]' '[:lower:]')
		binary_name=$(printf '%s' "${binary##*/}" | tr '[:upper:]' '[:lower:]')
		if [[ $image_name == "$binary_name" ]]; then path=$binary; fi
	fi
	name=""
	if [[ -r $path && $(od -An -tx1 -N2 <"$path") =~ ^[[:space:]]*4d[[:space:]]+5a[[:space:]]*$ ]]; then
		if [[ -n $symbolizer ]]; then
			name=$("$symbolizer" --relative-address --demangle --inlining --obj="$path" "0x$offset" 2>/dev/null | sed -n '1p' || true)
		fi
	elif [[ $(uname -s) == Darwin ]] && command -v atos >/dev/null 2>&1; then
		address=$(printf '0x%x' "$((base + 0x$offset))")
		name=$(atos -o "$path" -l "$base" "$address" 2>/dev/null | sed -n '1p' || true)
	elif command -v llvm-symbolizer >/dev/null 2>&1; then
		name=$(llvm-symbolizer --demangle --inlining --obj="$path" "0x$offset" 2>/dev/null | sed -n '1p' || true)
	elif command -v addr2line >/dev/null 2>&1; then
		name=$(addr2line -f -C -e "$path" "0x$offset" 2>/dev/null | sed -n '1p' || true)
	fi
	# atos can return the address unchanged when no symbol covers it.
	if [[ $name =~ ^0[xX][[:xdigit:]]+([[:space:]]|$) ]]; then name=""; fi
	[[ -n $name && $name != '??' ]] && printf '%s' "$name" || printf '<unresolved:%s>' "$token"
}

echo "profile version: $version"
echo "samples: $samples"
echo "dropped samples: $dropped"
echo "retained sample percentage: $(awk -v n="$samples" -v d="$((samples + dropped))" 'BEGIN { if (d) printf "%.2f%%", 100*n/d; else print "0.00%" }')"
echo "count percentage stack"
unresolved=0
while IFS=$'\t' read -r count stack; do
	[[ -n ${stack:-} ]] || continue
	resolved=""
	IFS=';' read -ra frames <<<"$stack"
	for address in "${frames[@]}"; do
		name=$(resolve "$address")
		[[ $name == '<unresolved:'* ]] && unresolved=$((unresolved + 1))
		resolved+="${resolved:+;}"$name
	done
	percentage=$(awk -v n="$count" -v d="$samples" 'BEGIN { if (d) printf "%.2f%%", 100*n/d; else print "0.00%" }')
	printf '%s\t%s\t%s\n' "$count" "$percentage" "$resolved"
done <"$tmp.stacks"
echo "unresolved addresses: $unresolved"
