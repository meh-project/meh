#!/usr/bin/env bash
# Compare cold static compiler builds on one machine, alternating the builders.
set -euo pipefail
if (( $# < 3 || $# > 4 )); then
	echo "usage: $0 pinned|BASELINE_REV BASELINE_BUILDER CANDIDATE_BUILDER [CANDIDATE_REV]" >&2
	exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
baseline_ref=$1
if [[ $baseline_ref == pinned ]]; then baseline_ref=$(cat "$root/scripts/static-build-baseline"); fi
baseline=$(git -C "$root" rev-parse --verify --end-of-options "$baseline_ref^{commit}")
candidate=$(git -C "$root" rev-parse --verify --end-of-options "${4:-HEAD}^{commit}")
builders=()
machine=$(uname -m)
for compiler in "$2" "$3"; do
	[[ -x $compiler && -f $compiler ]] || { echo "Missing executable $compiler" >&2; exit 2; }
	builders+=("$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")")
done

export LC_ALL=C TMPDIR=/tmp/meh-build
unset MEH_CACHE_COMPILER_EPOCH MEH_STDLIB MEH_PATH MEH_RUNTIME
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
mkdir -p "$TMPDIR"
sh "$root/scripts/check-build-size.sh"
work=$(mktemp -d "$TMPDIR/static-build-time.XXXXXX")
echo "Timing evidence in $work"
export MEH_CACHE_DIR="$work/cache" SELFHOST_SCRIPTS_DIR="$root/scripts"
. "$SELFHOST_SCRIPTS_DIR/selfhost-lib.sh"
trap 'rm -rf -- "$work/source" "$MEH_CACHE_DIR"' EXIT
git clone --quiet --shared --no-checkout "$root" "$work/source"
cd "$work/source"
printf 'baseline\t%s\t%s\ncandidate\t%s\t%s\n' "$baseline" "${builders[0]}" "$candidate" "${builders[1]}" > "$work/inputs.tsv"
shasum -a 256 "${builders[@]}" > "$work/builders.sha256"
printf 'pair\tbuilder\twall_s\tuser_s\tsystem_s\treachability_s\tfunctions_s\timage_sha256\n' > "$work/samples.tsv"

measure() {
	local pair=$1 variant=$2 rev=$baseline builder=${builders[0]}
	local log="$work/$pair-$variant.log"
	if [[ $variant == candidate ]]; then rev=$candidate; builder=${builders[1]}; fi
	git checkout --quiet --detach "$rev"
	rm -rf -- "$MEH_CACHE_DIR"
	rm -f mehc/mehc
	local extra_flags=()
	local trace_env=()
	if "$builder" build --help 2>&1 | grep -q -- '--trace-phases'; then
		extra_flags+=(--trace-phases)
	else
		trace_env=(MEH_TRACE_PHASES=1)
	fi
	if ! env "${trace_env[@]}" /usr/bin/time -p "$builder" build mehc --static "${extra_flags[@]}" > "$log" 2>&1; then
		tail -15 "$log" >&2
		return 1
	fi
	./mehc/mehc version >> "$log" 2>&1
	local digest
	digest=$(selfhost_hash mehc/mehc "$work")
	awk -v pair="$pair" -v variant="$variant" -v digest="$digest" -v machine="$machine" '
		/^MEH_METRIC .* cache-analysis-reused$/ { warm=1 }
		/: up to date \(cached\)$/ { warm=1 }
		/^MEH_PHASE END / && $5=="ok" { ms[$NF]+=$4 }
		/^real / { wall=$2 } /^user / { user=$2 } /^sys / { sys=$2 }
		END {
			if (warm || wall<=0 || user=="" || sys=="") exit 1
			if ((machine=="arm64" || machine=="aarch64") && (!ms["arm64-reachability"] || !ms["arm64-functions"])) exit 1
			printf "%s\t%s\t%.2f\t%.2f\t%.2f\t%.3f\t%.3f\t%s\n",pair,variant,wall,user,sys,ms["arm64-reachability"]/1000,ms["arm64-functions"]/1000,digest
		}' "$log" >> "$work/samples.tsv" || { echo "Invalid cold measurement in $log" >&2; return 1; }
	tail -1 "$work/samples.tsv"
	sh "$root/scripts/check-build-size.sh"
}
for pair in 1 2 3; do
	if (( pair == 2 )); then order=(candidate baseline); else order=(baseline candidate); fi
	for variant in "${order[@]}"; do measure "$pair" "$variant"; done
done
shasum -a 256 -c "$work/builders.sha256" >/dev/null
awk -f "$root/scripts/static-build-budget.awk" "$work/samples.tsv"
