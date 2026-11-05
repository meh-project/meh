#!/bin/sh
# Link baseline.o, candidate.o and an independently selected LLVM O2/O0 object
# with fixtures/amd64_leaf/compare.c (-DAMD64_COMPARE_THREE_WAY).
set -eu
executable=${1:?usage: amd64_pipeline_compare.sh EXECUTABLE CPU [TRIALS]}
cpu=${2:?Select an available CPU explicitly}
trials=${3:-18}
case "$trials" in ''|*[!0-9]*|0) exit 2;; esac
[ $((trials % 6)) = 0 ] || { printf 'Trials must be a multiple of six for order balance\n' >&2; exit 2; }
printf 'workload\tbackend\titerations\telapsed_ns\tchecksum\n'
for workload in Locals Sum While NoStep LoopShadow CallEightOdd WrapSigned NarrowI32 NarrowU8 Scramble FloatRecurrence Quotient QuotientWide CallGP CallFP; do
	count=10000000
	case "$workload" in Sum|While|NoStep|LoopShadow|Scramble|FloatRecurrence|CallGP|CallFP) count=1000000;; esac
	for backend in baseline candidate llvm; do taskset -c "$cpu" "$executable" "$workload" "$backend" 100000 > /dev/null; done
	trial=0
	while [ "$trial" -lt "$trials" ]; do
		case $((trial % 6)) in
			0) order='baseline candidate llvm';; 1) order='llvm candidate baseline';;
			2) order='candidate llvm baseline';; 3) order='baseline llvm candidate';;
			4) order='llvm baseline candidate';; 5) order='candidate baseline llvm';;
		esac
		previous=''
		for backend in $order; do
			row=$(taskset -c "$cpu" "$executable" "$workload" "$backend" "$count")
			checksum=${row##*	}
			case "$checksum" in ''|*[!0-9]*) printf 'Invalid timing row for %s\n' "$workload" >&2; exit 1;; esac
			if [ -n "$previous" ] && [ "$checksum" != "$previous" ]; then printf 'Timed checksum mismatch for %s\n' "$workload" >&2; exit 1; fi
			previous=$checksum; printf '%s\n' "$row"
		done
		trial=$((trial + 1))
	done
done
