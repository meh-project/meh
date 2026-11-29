# Require a repeatable slowdown within pairs. A single slow run cannot fail.
function median(a,b,c,   t) {
	if (a>b) { t=a; a=b; b=t }
	if (b>c) b=c
	return a>b ? a : b
}
BEGIN { FS="\t" }
NR==1 { for (i=3;i<=7;i++) metric[i]=$i; next }
{
	if ($1 !~ /^[123]$/ || $2 !~ /^(baseline|candidate)$/ || seen[$1,$2]++) exit 2
	for (i=3;i<=7;i++) {
		if ($i !~ /^[0-9]+([.][0-9]+)?$/) exit 2
		value[$1,$2,i]=$i+0
	}
}
END {
	if (NR!=7) exit 2
	printf "%-18s %10s %10s %12s\n","median seconds","baseline","candidate","paired delta"
	for (i=3;i<=7;i++) {
		over=0
		for (p=1;p<=3;p++) {
			if (!seen[p,"baseline"] || !seen[p,"candidate"]) exit 2
			b[p]=value[p,"baseline",i]; c[p]=value[p,"candidate",i]
			d[p]=c[p]-b[p]
			budget=(i==3 ? 0.05 : 0.10)*b[p]
			if (d[p]>budget && d[p]>1) over++
		}
		printf "%-18s %10.2f %10.2f %+11.2fs\n",metric[i],median(b[1],b[2],b[3]),median(c[1],c[2],c[3]),median(d[1],d[2],d[3])
		if ((i==3 || i>=6) && over>=2) {
			printf "Cold build regression in %s (%d of 3 pairs exceed budget)\n",metric[i],over > "/dev/stderr"
			failed=1
		}
	}
	if (failed) exit 1
}
