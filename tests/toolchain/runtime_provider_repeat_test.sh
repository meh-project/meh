#!/bin/sh
set -eu
compiler=${1:?compiler path required}
stdlib=${2:?standard library path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
mkdir -p "${TMPDIR:-$root/.bench-work}"
tmp=$(mktemp -d "${TMPDIR:-$root/.bench-work}/meh-provider-repeat.XXXXXX")
cleanup() {
	rc=$?
	if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else echo "Provider repeat artefacts: $tmp" >&2; fi
}
trap cleanup EXIT
limit=$(command -v gtimeout || command -v timeout)
mkdir -p "$tmp/project/mehc" "$tmp/project/stdlib" "$tmp/ordinary"
# Use the real runtime's complete import closure, keeping this provider
# lifecycle test independent of unrelated hosted modules.
for module in runtime ansi gzip io strings deflate os mehk; do
	cp -R "$stdlib/$module" "$tmp/project/stdlib/"
done
cat > "$tmp/project/mehc/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	project = mehk.Project("example.com/provider-repeat")
	target = project.Binary("demo")
	target.Source("main.meh")
	mehk.AddProject(project)
}
MEH
printf 'fn main() { println("provider repeat") }\n' > "$tmp/project/mehc/main.meh"
printf 'fn main() {}\n' > "$tmp/ordinary/main.meh"
printf 'user output\n' > "$tmp/ordinary/output"
shasum -a 256 "$tmp/ordinary/output" > "$tmp/user.sha256"
find "$tmp/project/stdlib" "$tmp/project/mehc" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
export MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" MEH_TRACE_PHASES=1
for step in first repeat; do
	"$limit" -k 5 120 "$compiler" build "$tmp/project/mehc" --stdlib "$tmp/project/stdlib" \
		--runtime auto --linker mld --strip never -o "$tmp/project/demo" > "$tmp/$step.log" 2>&1 || { cat "$tmp/$step.log" >&2; exit 1; }
	"$limit" -k 2 10 "$tmp/project/demo" > "$tmp/stdout"
	printf 'provider repeat\n' > "$tmp/expected.stdout"
	cmp "$tmp/expected.stdout" "$tmp/stdout"
	if [ "$step" = first ]; then
		find "$tmp/project" -name '*.dylib' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/provider-stat"
		stat -f '%N:%i:%m:%c:%z' "$tmp/project/demo" >> "$tmp/provider-stat"
		find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/record-stat"
	else
		grep -Fq "BUILD $tmp/project/demo: up to date (cached)" "$tmp/$step.log"
		grep -Fq 'libmeh_runtime.dylib: up to date (cached)' "$tmp/$step.log"
		grep -Fq 'libmeh_std.dylib: up to date (cached)' "$tmp/$step.log"
		for output in "$tmp/project/demo" libmeh_runtime.dylib libmeh_std.dylib; do
			grep -Fq "$output cache-analysis-reused" "$tmp/$step.log" || {
				echo "Warm build repeated analysis for $output" >&2
				exit 1
			}
		done
		if grep -Eq ' arm64-(reachability|validation|functions|object|link)$' "$tmp/$step.log"; then cat "$tmp/$step.log" >&2; exit 1; fi
		find "$tmp/project" -name '*.dylib' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/provider-stat-after"
		stat -f '%N:%i:%m:%c:%z' "$tmp/project/demo" >> "$tmp/provider-stat-after"
		find "$tmp/cache" -name '*.entry' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/record-stat-after"
		cmp "$tmp/provider-stat" "$tmp/provider-stat-after"
		cmp "$tmp/record-stat" "$tmp/record-stat-after"
	fi
done
printf 'Generated runtime and standard library refresh without --force: passed\n'
find "$tmp/project" -name '*.dylib' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/forced-provider-stat"
"$limit" -k 5 120 "$compiler" build "$tmp/project/mehc" --stdlib "$tmp/project/stdlib" \
	--runtime auto --linker mld --strip never --force -o "$tmp/project/demo" > "$tmp/forced.log" 2>&1 || { cat "$tmp/forced.log" >&2; exit 1; }
grep -Fq 'libmeh_runtime.dylib: up to date (cached)' "$tmp/forced.log"
grep -Fq 'libmeh_std.dylib: up to date (cached)' "$tmp/forced.log"
grep -Fq " -> $tmp/project/demo: compiling" "$tmp/forced.log"
if grep -Fq "BUILD $tmp/project/demo: up to date (cached)" "$tmp/forced.log"; then echo 'Forced programme reused its cache' >&2; exit 1; fi
find "$tmp/project" -name '*.dylib' -type f -exec stat -f '%N:%i:%m:%c:%z' {} + | sort > "$tmp/forced-provider-stat-after"
cmp "$tmp/forced-provider-stat" "$tmp/forced-provider-stat-after"
"$limit" -k 2 10 "$tmp/project/demo" > "$tmp/stdout"
cmp "$tmp/expected.stdout" "$tmp/stdout"
printf 'Forced programme rebuild preserves warm dependency hits and metadata: passed\n'
header="$tmp/project/mehc/darwin-arm64/auto/meh_std.h"
cp "$header" "$tmp/expected-meh_std.h"
printf 'stale generated header\n' > "$header"
"$limit" -k 5 120 "$compiler" build "$tmp/project/mehc" --stdlib "$tmp/project/stdlib" \
	--runtime auto --linker mld --strip never --force -o "$tmp/project/demo" > "$tmp/repair.log" 2>&1 || { cat "$tmp/repair.log" >&2; exit 1; }
grep -Fq 'libmeh_runtime.dylib: up to date (cached)' "$tmp/repair.log"
grep -Fq 'libmeh_std.dylib: up to date (cached)' "$tmp/repair.log"
cmp "$tmp/expected-meh_std.h" "$header"
printf 'Forced programme rebuild repairs stale generated provider headers from cache: passed\n'
find "$tmp/project/mehc/darwin-arm64" -type f -exec shasum -a 256 {} + > "$tmp/providers.sha256"
shasum -a 256 "$tmp/project/demo" "$tmp/project/libmeh_runtime.dylib" "$tmp/project/libmeh_std.dylib" >> "$tmp/providers.sha256"
cat > "$tmp/failing-linker" <<'SH'
#!/bin/sh
echo 'selected provider link failure' >&2
exit 1
SH
chmod +x "$tmp/failing-linker"
if "$limit" -k 5 120 "$compiler" build "$tmp/project/mehc" --stdlib "$tmp/project/stdlib" \
	--runtime auto --linker "$tmp/failing-linker" --strip never -o "$tmp/project/demo" > "$tmp/failure.log" 2>&1; then
	echo 'Failing provider linker was accepted' >&2; exit 1
fi
grep -q 'selected provider link failure' "$tmp/failure.log"
shasum -a 256 -c "$tmp/providers.sha256" > "$tmp/providers.verify.log"
if "$limit" -k 5 120 "$compiler" build "$tmp/ordinary/main.meh" --stdlib "$tmp/project/stdlib" \
	--static-runtime --static-stdlib --linker mld -o "$tmp/ordinary/output" > "$tmp/ordinary.log" 2>&1; then
	echo 'Ordinary foreign output was overwritten' >&2; exit 1
fi
grep -q 'already exists' "$tmp/ordinary.log"
shasum -a 256 -c "$tmp/user.sha256" > "$tmp/user.verify.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
printf 'Failed refresh preserves providers; ordinary output guard remains: passed\n'
