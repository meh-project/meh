#!/bin/sh
set -eu

compiler=$1
stdlib=$2
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-transitive.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "cache_transitive_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

mkdir -p "$tmp/project/app" "$tmp/project/util"
cat >"$tmp/project/mehkfile" <<'MEHK'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/cache-transitive")
	b = p.Binary("appbin")
	b.Source("app")
	mehk.AddProject(p)
}
MEHK
cat >"$tmp/project/util/util.meh" <<'MEH'
@mod util

fn Value() int64
{
	ret 1
}
MEH
cat >"$tmp/project/app/main.meh" <<'MEH'
@inc util

fn main()
{
	println("value={}", util.Value())
}
MEH

MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$stdlib" --static-runtime --static-stdlib "$tmp/project" \
	>"$tmp/first.log" 2>&1 || {
	cat "$tmp/first.log" >&2
	fail "first project build failed"
}
"$tmp/project/appbin" | grep -q "value=1" || fail "first build did not run"

# An unchanged rebuild is served from the cache.
MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$stdlib" --static-runtime --static-stdlib "$tmp/project" \
	>"$tmp/second.log" 2>&1 || {
	cat "$tmp/second.log" >&2
	fail "second project build failed"
}
grep -q "up to date (cached)" "$tmp/second.log" || fail "unchanged rebuild was not cached"

# Editing a module outside the primary's directory must invalidate the cache.
sed -i.bak 's/ret 1/ret 2/' "$tmp/project/util/util.meh"
MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$stdlib" --static-runtime --static-stdlib "$tmp/project" \
	>"$tmp/third.log" 2>&1 || {
	cat "$tmp/third.log" >&2
	fail "third project build failed"
}
"$tmp/project/appbin" | grep -q "value=2" || fail "stale binary after editing a transitive module"

# Resolved native inputs can live outside the project source tree. Reuse one
# runtime cache and the same cold/hit/edit checks for both implementation forms.
mkdir -p "$tmp/assets"
kinds=c
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) kinds='c asm' ;; esac
write_native()
{
	value=$1
	if [ "$kind" = c ]; then
		printf 'long long cacheNativeValue(void) { return %s; }\n' "$value" > "$asset"
	else
		printf '.text\n.globl _cacheNativeValue\n.p2align 2\n_cacheNativeValue:\n mov x0, #%s\n ret\n' "$value" > "$asset"
	fi
}
for kind in $kinds; do
	dir="$tmp/native-$kind"
	mkdir "$dir"
	extension=c
	if [ "$kind" = asm ]; then extension=s; fi
	asset="$tmp/assets/probe.$extension"
	directive="@impl c cacheNativeValue \"$asset\""
	if [ "$kind" = asm ]; then directive="@asm darwin/arm64 \"$asset\""; fi
	cat > "$dir/main.meh" <<MEH
$directive
extern fn cacheNativeValue() int64
fn main() { println(cacheNativeValue()) }
MEH
	for state in cold warm edited; do
		expected=17
		if [ "$state" = edited ]; then expected=23; fi
		if [ "$state" != warm ]; then write_native "$expected"; fi
		MEH_CACHE_DIR="$tmp/native-cache" "$compiler" build "$dir/main.meh" \
			--stdlib "$stdlib" --static-runtime --static-stdlib -o "$dir/app" \
			> "$dir/$state.log" 2>&1 || {
			cat "$dir/$state.log" >&2
			fail "$kind $state: native-input build failed"
		}
		[ "$("$dir/app")" = "$expected" ] || fail "$kind $state: stale native implementation"
		if [ "$state" = warm ]; then
			grep -Fq "$dir/app: up to date (cached)" "$dir/$state.log" || fail "$kind: unchanged build missed cache"
		fi
	done
done

echo "build cache transitive invalidation: ok"
