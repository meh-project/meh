#!/bin/sh
set -eu
compiler=${1:?usage: mehk_plan_context_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-plan-context.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mehk plan context artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
export MEH_BACKEND= CC=/__unused_plan_cc__ CXX=/__unused_plan_cxx__
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for scenario in ${MEH_PLAN_CONTEXT_CASES:-package install hook hook_import}; do
 project="$tmp/$scenario"
 mkdir "$project"
 printf 'fn main() int64 { ret 17 }\n' > "$project/main.meh"
 : > "$project/counter"
 export MEH_PLAN_COUNTER="$project/counter" MEH_PLAN_MARKER="$project/marker" MEH_PLAN_PROJECT="$project" MEH_CACHE_DIR="$tmp/cache-$scenario"
 cat > "$project/mehkfile" <<'MEH'
@inc mehk
@inc os
fn targets()
{
	path, _ = os.Getenv("MEH_PLAN_COUNTER")
	previous, _ = os.Readfile(path)
	_ = os.Writefile(path, previous + "x")
	p = mehk.Project("example.test/plan-context")
	b = p.Binary("probe")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
 if [ "$scenario" = package ]; then
  "$limit" -k 5 90 "$compiler" package "$project" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld --format zip --output "$tmp/result.zip" > "$tmp/package.log" 2>&1 || { cat "$tmp/package.log" >&2; exit 1; }
  test "$(cat "$project/counter")" = x
  printf 'ok package builds its once-evaluated graph\n'
 elif [ "$scenario" = install ]; then
  "$limit" -k 5 90 "$compiler" install "$project" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld --prefix "$tmp/installed" > "$tmp/install.log" 2>&1 || { cat "$tmp/install.log" >&2; exit 1; }
  test "$(cat "$project/counter")" = x
  status=0
  "$tmp/installed/bin/probe" || status=$?
  test "$status" = 17
  printf 'ok install builds and executes its once-evaluated graph\n'
 else
  cat >> "$project/mehkfile" <<'MEH'
fn after()
{
	path, _ = os.Getenv("MEH_PLAN_MARKER")
	_ = os.Writefile(path, "A")
}
MEH
  if [ "$scenario" = hook_import ]; then
   mkdir "$project/helper"
   printf '@mod helper\nfn Tag() string { ret "held" }\n' > "$project/helper/tag.meh"
   { printf '@inc helper\n'; sed 's/os.Writefile(path, "A")/os.Writefile(path, "A" + helper.Tag())/' "$project/mehkfile"; } > "$project/with-helper"
   mv "$project/with-helper" "$project/mehkfile"
  fi
  sed 's/os.Writefile(path, "A"/os.Writefile(path, "B"/' "$project/mehkfile" > "$project/next-plan"
  cat > "$tmp/linker with spaces" <<'SH'
#!/bin/sh
set -eu
/usr/bin/ld "$@"
cp "$MEH_PLAN_PROJECT/next-plan" "$MEH_PLAN_PROJECT/mehkfile"
if [ -d "$MEH_PLAN_PROJECT/helper" ]; then mv "$MEH_PLAN_PROJECT/helper" "$MEH_PLAN_PROJECT/held-helper"; fi
SH
  chmod +x "$tmp/linker with spaces"
  build() { "$limit" -k 5 90 "$compiler" build "$project" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker "$tmp/linker with spaces"; }
  cp "$project/mehkfile" "$project/initial-plan"
  build > "$tmp/hook-first.log" 2>&1 || { cat "$tmp/hook-first.log" >&2; exit 1; }
  expected=A; if [ "$scenario" = hook_import ]; then expected=Aheld; fi
  test "$(cat "$project/marker")" = "$expected"
  test "$(cat "$project/counter")" = xx
  # Shell linker wrappers deliberately cannot supply complete provider inputs.
  # Prove held hooks with the mutation above, then test cache identities with
  # the internal linker so cache assertions do not depend on an unsafe wrapper.
  if [ "$scenario" = hook_import ]; then mv "$project/held-helper" "$project/helper"; fi
  cp "$project/initial-plan" "$project/mehkfile"
  build_cacheable() { "$limit" -k 5 90 "$compiler" build "$project" --stdlib "$stdlib" --runtime none --static-runtime --static-stdlib --linker=mld; }
  build_cacheable > "$tmp/hook-cache-first.log" 2>&1 || { cat "$tmp/hook-cache-first.log" >&2; exit 1; }
  entry=$(find "$tmp/cache-$scenario" -name probe.entry -type f)
  test -n "$entry"
  head -n 2 "$entry" | tail -n 1 > "$tmp/first.identity"
  find "$tmp/cache-$scenario" -name libmeh_runtime.entry -type f -exec shasum -a 256 {} + > "$tmp/runtime.sha256"
  test -s "$tmp/runtime.sha256"
  cp "$project/next-plan" "$project/mehkfile"
  build_cacheable > "$tmp/hook-next.log" 2>&1 || { cat "$tmp/hook-next.log" >&2; exit 1; }
  expected=B; if [ "$scenario" = hook_import ]; then expected=Bheld; fi
  test "$(cat "$project/marker")" = "$expected"
  head -n 2 "$entry" | tail -n 1 > "$tmp/next.identity"
  if cmp -s "$tmp/first.identity" "$tmp/next.identity"; then printf 'changed plan source reused old target identity\n' >&2; exit 1; fi
  shasum -a 256 -c "$tmp/runtime.sha256" > "$tmp/runtime.verify.log"
  printf 'ok hooks retain consumed sources, changed plans invalidate targets, runtime cache remains independent\n'
 fi
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"
