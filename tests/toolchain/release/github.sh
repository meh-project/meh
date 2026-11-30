#!/bin/bash
set -eu
state=$RELEASE_FIXTURE/github
mkdir -p "$state/assets"
case "$1 $2" in
'api --paginate')
	case $4 in
	*/assets\?*)
		printf '[['
		sep=
		for file in "$state/assets/"*; do
			[ -f "$file" ] || continue
			printf '%s' "$sep"; sep=,
			h=$(shasum -a 256 "$file"); h=${h%% *}
			jq -n --arg name "${file##*/}" --arg digest "sha256:$h" --argjson size "$(wc -c <"$file")" '{name:$name,size:$size,digest:$digest,state:"uploaded"}'
		done
		printf ']]' ;;
	*) if [ -f "$state/release" ]; then jq -s '[.]' "$state/release"; else printf '[[]]'; fi ;;
	esac ;;
'release create')
	jq -n --arg tag "$3" --rawfile body "${!#}" '{id:1,tag_name:$tag,draft:true,body:$body}' > "$state/release" ;;
'release upload')
	[ ! -e "$state/assets/${4##*/}" ] || exit 8
	if [ -e "$state/interrupt" ] && [ "$(ls -1 "$state/assets" | wc -l)" -ge 2 ]; then exit 9; fi
	cp "$4" "$state/assets/" ;;
'release edit')
	jq '.draft=false' "$state/release" > "$state/public"; mv "$state/public" "$state/release" ;;
*) exit 2 ;;
esac
