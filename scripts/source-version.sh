#!/bin/sh
set -eu
repo=${1:?expected source directory}
head=$(git -C "$repo" rev-parse --verify HEAD 2>/dev/null) || { echo dev; exit; }
tags=$(git -C "$repo" tag --merged HEAD --sort=-v:refname --format='%(refname:strip=2) %(objectname) %(*objectname)')
row=$(printf '%s\n' "$tags" | awk '$1 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ {print; exit}')
set -- $row
base=${1:-dev}
if [ "${2:-}" = "$head" ] || [ "${3:-}" = "$head" ]; then
	if changes=$(git -C "$repo" status --porcelain --untracked-files=no) && [ -z "$changes" ]; then
		echo "$base"
		exit
	fi
fi
day=${MEH_BUILD_DATE:-$(date -u +%Y%m%d)}
case $day in ????????) ;; *) exit 2 ;; esac
case $day in *[!0-9]*) exit 2 ;; esac
printf '%s-%.8s-%s\n' "$base" "$head" "$day"
