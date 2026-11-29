#!/bin/sh
# Exercise the cold-build gate without depending on machine speed.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
for scenario in stable outlier wall reachability functions threshold short_phase incomplete; do
	status=0
	awk -v scenario="$scenario" 'BEGIN {
		print "pair\tbuilder\twall_s\tuser_s\tsystem_s\treachability_s\tfunctions_s\timage_sha256"
		for (p=1;p<=3;p++) {
			r=(scenario=="short_phase" ? 1 : 15)
			print p "\tbaseline\t100\t90\t5\t" r "\t60\timage"
			w=100; f=60
			if ((scenario=="wall" && p>=2) || (scenario=="outlier" && p==1)) w=107
			if (scenario=="reachability" && p!=2) r=17
			if (scenario=="functions" && p<=2) f=67
			if (scenario=="threshold") { w=105; r=16.5; f=66 }
			if (scenario=="short_phase") r=1.8
			if (scenario!="incomplete" || p!=3)
				print p "\tcandidate\t" w "\t90\t5\t" r "\t" f "\timage"
		}
	}' | awk -f "$root/scripts/static-build-budget.awk" >/dev/null 2>&1 || status=$?
	case "$scenario:$status" in
		stable:0|outlier:0|threshold:0|short_phase:0|wall:1|reachability:1|functions:1|incomplete:2) ;;
		*) echo "Unexpected build budget status $status for $scenario" >&2; exit 1 ;;
	esac
done
