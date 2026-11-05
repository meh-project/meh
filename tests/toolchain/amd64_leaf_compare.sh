#!/bin/sh
# Run on Linux after linking compare.c with native leaf.o and the LLVM control.
# Both objects must come from the same source and analysed frontend revision.
set -eu
executable=${1:?usage: amd64_leaf_compare.sh COMPARISON_EXECUTABLE CPU [PAIRS]}
cpu=${2:?Select an available CPU explicitly}
pairs=${3:-16}
case "$pairs" in ''|*[!0-9]*|0) exit 2;; esac
printf 'workload\tbackend\titerations\telapsed_ns\tchecksum\n'
for workload in Locals Sum While NoStep LoopShadow CallEightOdd WrapSigned NarrowI32 NarrowU8 Scramble FloatRecurrence Quotient QuotientWide; do
	count=10000000
	case "$workload" in Sum|While|NoStep|LoopShadow|Scramble|FloatRecurrence) count=1000000;; esac
	# Warm both functions before collecting alternating, order-balanced pairs.
	taskset -c "$cpu" "$executable" "$workload" native 100000 > /dev/null
	taskset -c "$cpu" "$executable" "$workload" llvm 100000 > /dev/null
	pair=0
	while [ "$pair" -lt "$pairs" ]; do
		order='native llvm'
		if [ $((pair % 2)) = 1 ]; then order='llvm native'; fi
		previous=''
		for backend in $order; do
			row=$(taskset -c "$cpu" "$executable" "$workload" "$backend" "$count")
			checksum=${row##*	}
			case "$checksum" in ''|*[!0-9]*) printf 'Invalid timing row for %s\n' "$workload" >&2; exit 1;; esac
			if [ -n "$previous" ] && [ "$checksum" != "$previous" ]; then
				printf 'Timed checksum mismatch for %s\n' "$workload" >&2; exit 1
			fi
			previous=$checksum
			printf '%s\n' "$row"
		done
		pair=$((pair + 1))
	done
done
