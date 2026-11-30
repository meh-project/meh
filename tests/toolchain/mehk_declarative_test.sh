#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mehc=${MEHC:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-mehk-declarative.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "$mehc"

fail()
{
	echo "mehk_declarative: $*" >&2
	exit 1
}

[ -x "$mehc" ] || fail "compiler not found: $mehc"

# Declarative mehkfile evaluation lives in the self-hosted compiler. CTest
# provides stage 1 as a seed, so make a temporary stage-2 compiler first.
if ! "$mehc" plan --help >/dev/null 2>&1; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/bootstrap-cache" "$mehc" build "$root/mehc" \
			-o "$tmp/mehc" --force >"$tmp/bootstrap-output" 2>"$tmp/bootstrap-error" || {
			cat "$tmp/bootstrap-error" >&2
			fail "could not build stage2 compiler"
		}
	mehc="$tmp/mehc"
fi

mkdir -p "$tmp/project/src" "$tmp/project/assets" "$tmp/project/scripts"
cat >"$tmp/project/mehkfile" <<'EOF'
@inc mehk
@inc os

const AppModule:string = "example.com/acme/app"
const ToolModule:string = "example.com/acme/tool"
app:mehk.Project
tool:mehk.Project
platform:mehk.Project

fn targets()
{
	app = mehk.Project(AppModule)
	b = app.Binary("app")
	b.Source("src")
	b.Optimisation("release", "balanced")
	b.LinkFlags("release", "-s")
	b.Framework("Foundation")
	b.Optimisation("debug", "debug")
	s = app.StaticLibrary("math")
	s.Source("math.meh")
	d = app.SharedLibrary("mathshared")
	d.Source("math.meh")
	e = app.SharedLibrary("dependent")
	e.Source("dependent.meh")
	c = app.Binary("consumer")
	c.Source("consumer.meh")
	app.Document("README.md")
	app.Asset("assets")
	app.Script("scripts/generate.meh")

	tool = mehk.Project(ToolModule)
	t = tool.Binary("tool")
	t.Source("tool.meh")
	mehk.AddProject(app, tool)
}

fn targetsDarwin()
{
	platform = mehk.Project("example.com/acme/platform")
	b = platform.Binary("platform")
	b.Source("platform.meh")
	mehk.AddProject(platform)
}

fn configure()
{
	app.Version("v1.2.3")
	app.InstallBin("sbin")
	app.InstallLib("lib/meh")
	app.InstallShare("share/meh")
	app.Package("tgz")
	app.Package("zip")
}

fn cleanup()
{
	dir, _ = os.Getenv("MEHK_DIR")
	os.Writefile(dir + "/cleanup.marker", "done")
}
EOF
cat >"$tmp/project/src/main.meh" <<'EOF'
fn main() { println("app") }
EOF
cat >"$tmp/project/math.meh" <<'EOF'
fn Add(a:int64, b:int64) int64 { ret a + b }
EOF
case "$(uname -s)" in
Darwin) shared_name=libmathshared.dylib ;;
*) shared_name=libmathshared.so ;;
esac
cat >"$tmp/project/dependent.meh" <<EOF
@dynlib "$shared_name"

extern fn Add(a:int64, b:int64) int64

fn Twice(n:int64) int64 { ret Add(n, n) }
EOF
cat >"$tmp/project/consumer.meh" <<EOF
@dynlib "libdependent${shared_name#libmathshared}"

extern fn Twice(n:int64) int64

fn main()
{
	if Twice(21) != 42 { exit(1) }
	println("42")
}
EOF
cat >"$tmp/project/tool.meh" <<'EOF'
fn main() { println("tool") }
EOF
cat >"$tmp/project/platform.meh" <<'EOF'
fn main() { println("platform") }
EOF
printf '# declarative fixture\n' >"$tmp/project/README.md"
printf 'asset\n' >"$tmp/project/assets/data.txt"
printf '// script\n' >"$tmp/project/scripts/generate.meh"

# plan evaluates and freezes the same declarations, but must never compile,
# stage, package, write a project cache, or run cleanup().
MEH_CACHE_DIR="$tmp/cache" "$mehc" plan "$tmp/project" >"$tmp/plan.log" || {
	cat "$tmp/plan.log" >&2
	fail "declarative plan failed"
}
grep -q 'Mehc plan (mehc-plan/v1)' "$tmp/plan.log" || fail "human plan schema missing"
grep -q 'Package formats: tgz, zip' "$tmp/plan.log" || fail "human plan formats missing"
grep -q 'Output: app' "$tmp/plan.log" || fail "human plan binary output missing"
grep -q 'Output: libmath.a' "$tmp/plan.log" || fail "human plan static-library output missing"
grep -q 'Install roots: bin=sbin, lib=lib/meh, share=share/meh' "$tmp/plan.log" || fail "human plan install roots missing"
grep -q 'Documents: README.md -> share/meh/docs/README.md' "$tmp/plan.log" || fail "human plan documents missing"
grep -q 'Assets: assets -> share/meh/assets' "$tmp/plan.log" || fail "human plan assets missing"
grep -q 'Scripts: scripts/generate.meh -> share/meh/scripts/generate.meh' "$tmp/plan.log" || fail "human plan scripts missing"
grep -q 'optimisation: balanced (declared)' "$tmp/plan.log" || fail "human plan optimisation policy missing"
grep -q 'Compile flags: .*; link flags: -s' "$tmp/plan.log" || fail "human plan target policy missing"
grep -q 'Frameworks: Foundation' "$tmp/plan.log" || fail "human plan framework missing"
[ ! -e "$tmp/project/app" ] || fail "plan built a binary"
[ ! -e "$tmp/project/libmath.a" ] || fail "plan built a library"
[ ! -e "$tmp/project/.meh" ] || fail "plan wrote project cache"
[ ! -e "$tmp/project/cleanup.marker" ] || fail "plan ran cleanup"

MEH_CACHE_DIR="$tmp/cache" "$mehc" plan --json "$tmp/project" >"$tmp/plan.json" || fail "JSON plan failed"
grep -q '"schema":"mehc-plan/v1"' "$tmp/plan.json" || fail "JSON plan schema missing"
grep -q '"output":"app"' "$tmp/plan.json" || fail "JSON plan output missing"
grep -q '"destination":"share/meh/assets"' "$tmp/plan.json" || fail "JSON plan category destination missing"
grep -q '"packageFormats":\["tgz","zip"\]' "$tmp/plan.json" || fail "JSON plan formats missing"
grep -q '"frameworks":\["Foundation"\]' "$tmp/plan.json" || fail "JSON plan framework missing"

(unset CXX; PATH=/usr/bin:/bin  MEH_CACHE_DIR="$tmp/cache" "$mehc" plan -T riscv64-unknown-linux-gnu "$tmp/project" >"$tmp/cross-plan.log") || fail "cross plan failed"
if grep -q 'Target: binary platform' "$tmp/cross-plan.log"; then fail "cross plan selected the wrong platform hook"; fi
grep -q 'Toolchain: unavailable' "$tmp/cross-plan.log" || fail "cross plan did not report unavailable toolchain"
[ ! -e "$tmp/project/app" ] || fail "cross plan built a binary"

printf 'preserve output\n' >"$tmp/ambiguous-output"
if "$mehc" build "$tmp/project" -o "$tmp/ambiguous-output" >"$tmp/ambiguous-output.log" 2>&1; then
	fail "multi-target plan accepted a single output override"
fi
grep -q -- '--output requires exactly one build target' "$tmp/ambiguous-output.log" || fail "ambiguous output diagnostic missing"
[ "$(cat "$tmp/ambiguous-output")" = 'preserve output' ] || fail "ambiguous build replaced existing output"
[ ! -e "$tmp/project/app" ] || fail "ambiguous output build compiled a target"

MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$tmp/project" --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "declarative build failed"
}
if grep -q 'meh_runtime_external.meh\|meh_std_external.meh' "$tmp/build.log"; then fail "declarative build rebuilt installed Meh libraries"; fi
[ -x "$tmp/project/app" ] || fail "binary target missing"
[ -x "$tmp/project/tool" ] || fail "repeated project registration missing"
[ -x "$tmp/project/consumer" ] || fail "dynamic-library consumer target missing"
[ -f "$tmp/project/libmath.a" ] || fail "static library missing"
object_symbols=$("$object_inspector" -gU "$tmp/project/libmath.a") || exit 1
printf '%s\n' "$object_symbols" | grep -q 'math.Add' || fail "static library omitted exported Meh ABI"
[ -f "$tmp/project/math.h" ] || fail "static library header missing"
case "$(uname -s)" in
Darwin) shared=libmathshared.dylib; platform=platform ;;
*) shared=libmathshared.so; platform= ;;
esac
[ -f "$tmp/project/$shared" ] || fail "shared library missing"
case "$(uname -s)" in
Darwin) dependent=libdependent.dylib ;;
*) dependent=libdependent.so ;;
esac
[ -f "$tmp/project/$dependent" ] || fail "dependent shared library missing"
case "$(uname -s)" in
Darwin) otool -L "$tmp/project/$shared" | grep -q 'meh_runtime' || fail "default shared library omitted the runtime" ;;
esac
if [ -n "$platform" ]; then [ -x "$tmp/project/$platform" ] || fail "Darwin hook target missing"; fi

MEH_CACHE_DIR="$tmp/cache" "$mehc" run "$tmp/project" tool >"$tmp/run.log" 2>&1 || fail "named declarative run failed"
grep -qx 'tool' "$tmp/run.log" || fail "named declarative run selected the wrong target"
prefix="$tmp/prefix"
MEH_CACHE_DIR="$tmp/cache" "$mehc" install --prefix "$prefix" "$tmp/project" >"$tmp/install.log" 2>&1 || fail "declarative install failed"
[ -x "$prefix/sbin/app" ] || fail "install omitted configured binary"
[ -x "$prefix/bin/tool" ] || fail "install omitted default binary"
[ -f "$prefix/lib/meh/libmath.a" ] || fail "install omitted configured static library"
case "$(uname -s)" in Darwin) suffix=dylib ;; *) suffix=so ;; esac
[ -f "$prefix/lib/meh/libmeh_runtime.$suffix" ] || fail "install omitted shared runtime"
[ -f "$prefix/lib/meh/libmeh_std.$suffix" ] || fail "install omitted shared standard library"
[ "$("$prefix/sbin/app")" = app ] || fail "installed executable could not load shared Meh libraries"
[ -f "$prefix/share/meh/docs/README.md" ] || fail "install omitted document"

MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$tmp/project" >"$tmp/cached.log" 2>&1 || fail "cached declarative build failed"
grep -q 'up to date (cached)' "$tmp/cached.log" || fail "target cache did not hit"

MEH_CACHE_DIR="$tmp/cache" "$mehc" package --format tgz --shared-runtime external "$tmp/project" \
	--output "$tmp/project/project.tar.gz" >"$tmp/package.log" || {
	cat "$tmp/package.log" >&2
	fail "external-runtime package failed"
}
case "$(uname -s)" in Darwin) runtime=libmeh_runtime.dylib ;; *) runtime=libmeh_runtime.so ;; esac
[ ! -e "$tmp/project/$runtime" ] || fail "external shared runtime was rebuilt in the project"
[ ! -e "$tmp/project/libmeh_std.$suffix" ] || fail "external standard library was rebuilt in the project"
case "$(uname -s)" in
Darwin) otool -L "$tmp/project/$shared" | grep -q "$runtime" || fail "external shared library did not link runtime" ;;
esac
case "$(uname -s)" in
Darwin) otool -L "$tmp/project/$dependent" | grep -q "$runtime" || fail "dependent shared library did not link runtime" ;;
esac
nm "$prefix/lib/meh/$runtime" 2>/dev/null | grep -Eq '[[:space:]]T[[:space:]].*mehfn\.MehRuntimeABI' || fail "external runtime omitted ABI entry"
if nm "$tmp/project/$shared" 2>/dev/null | grep -Eq '[[:space:]]T[[:space:]].*mehfn\.runtimeStartup'; then
	fail "external shared library embedded runtime startup"
fi
if nm "$tmp/project/$dependent" 2>/dev/null | grep -Eq '[[:space:]]T[[:space:]].*mehfn\.runtimeStartup'; then
	fail "dependent shared library embedded runtime startup"
fi
if nm "$tmp/project/app" 2>/dev/null | grep -Eq '[[:space:]]T[[:space:]].*mehfn\.runtimeStartup'; then
	fail "external executable embedded runtime startup"
fi
"$tmp/project/app" >"$tmp/external-runtime.log" 2>&1 || fail "external-runtime executable failed"
grep -qx 'app' "$tmp/external-runtime.log" || fail "external runtime executable produced wrong output"
"$tmp/project/consumer" >"$tmp/external-consumer.log" 2>&1 || fail "external-runtime library consumer failed"
grep -qx '42' "$tmp/external-consumer.log" || fail "external runtime library consumer produced wrong output"
tar -tzf "$tmp/project/project.tar.gz" | grep -q "lib/meh/$runtime" || fail "package omitted external runtime"
tar -tzf "$tmp/project/project.tar.gz" | grep -q "lib/meh/libmeh_std.$suffix" || fail "package omitted external standard library"
tar -tzf "$tmp/project/project.tar.gz" | grep -q 'share/meh/docs/README.md' || fail "package omitted document"
tar -tzf "$tmp/project/project.tar.gz" | grep -q 'share/meh/assets/data.txt' || fail "package omitted configured asset"
tar -tzf "$tmp/project/project.tar.gz" | grep -q 'share/meh/scripts/generate.meh' || fail "package omitted configured script"

MEH_CACHE_DIR="$tmp/cache" "$mehc" package --format tgz --shared-runtime external "$tmp/project" \
	--output "$tmp/project/project.tar.gz" >"$tmp/package-cached.log" 2>&1 || fail "cached package failed"
grep -q 'cached' "$tmp/package-cached.log" || fail "package cache did not hit"
MEH_CACHE_DIR="$tmp/cache" "$mehc" package --format tgz --shared-runtime external "$tmp/project" \
	--output "$tmp/project/project.tar.gz" --force >"$tmp/package-forced.log" 2>&1 || fail "forced package failed"
if grep -q 'PACKAGE: .*cached' "$tmp/package-forced.log"; then fail "--force reused the package archive cache"; fi
printf 'asset changed\n' >"$tmp/project/assets/data.txt"
MEH_CACHE_DIR="$tmp/cache" "$mehc" package --format tgz --shared-runtime external "$tmp/project" \
	--output "$tmp/project/project.tar.gz" >"$tmp/package-changed.log" 2>&1 || fail "asset-invalidated package failed"
if grep -q 'PACKAGE: .*cached' "$tmp/package-changed.log"; then fail "asset change did not invalidate package"; fi
tar -xOzf "$tmp/project/project.tar.gz" 'project/share/meh/assets/data.txt' | grep -q 'asset changed' || fail "package did not refresh asset"

# A binary-only plan can opt into the external runtime without declaring any
# shared library: the executable imports the runtime instead of embedding it.
binonly="$tmp/binonly"
mkdir -p "$binonly"
cat >"$binonly/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/binonly")
	b = p.Binary("binonly")
	b.Source("main.meh")
	mehk.AddProject(p)
}
EOF
printf 'fn main() { println("binonly") }\n' >"$binonly/main.meh"
MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$binonly" --shared-runtime external --force \
	>"$tmp/binonly-build.log" 2>&1 || {
	cat "$tmp/binonly-build.log" >&2
	fail "binary-only external-runtime build failed"
}
[ ! -e "$binonly/$runtime" ] || fail "binary-only plan rebuilt the external runtime"
case "$(uname -s)" in
Darwin) otool -L "$binonly/binonly" | grep -q "$runtime" || fail "binary-only executable did not link the runtime" ;;
esac
if nm "$binonly/binonly" 2>/dev/null | grep -Eq '[[:space:]]T[[:space:]].*mehfn\.runtimeStartup'; then
	fail "binary-only executable embedded runtime startup"
fi
"$binonly/binonly" >"$tmp/binonly.log" 2>&1 || fail "binary-only executable failed"
grep -qx 'binonly' "$tmp/binonly.log" || fail "binary-only executable produced wrong output"

MEH_CACHE_DIR="$tmp/cache" "$mehc" package "$tmp/project" >"$tmp/package-formats.log" 2>&1 || fail "multi-format package failed"
case "$(uname -s)" in
Darwin) native_os=darwin ;;
FreeBSD) native_os=freebsd ;;
OpenBSD) native_os=openbsd ;;
NetBSD) native_os=netbsd ;;
*) native_os=linux ;;
esac
case "$(uname -m)" in
arm64|aarch64) native_arch=arm64 ;;
*) native_arch=x86_64 ;;
esac
archive_base="$tmp/project/dist/project-dev-$native_os-$native_arch"
[ -f "$archive_base.tgz" ] || {
	find "$tmp/project/dist" -maxdepth 1 -type f -print >&2
	fail "default tgz package missing"
}
[ -f "$archive_base.zip" ] || {
	find "$tmp/project/dist" -maxdepth 1 -type f -print >&2
	fail "declared zip package missing"
}
[ ! -e "$tmp/project/project-pkg.tgz" ] || fail "implicit package remained in project root"

# A target-free project keeps source-version naming coverage independent from
# the multi-target cache fixture above.
version_project="$tmp/version-project"
mkdir "$version_project"
printf '%s\n' \
	'@inc mehk' \
	'' \
	'fn targets()' \
	'{' \
	'p = mehk.Project("example.com/acme/version-project")' \
	'p.Document("README.md")' \
	'mehk.AddProject(p)' \
	'}' >"$version_project/mehkfile"
printf '# version fixture\n' >"$version_project/README.md"
git -C "$version_project" init -q
git -C "$version_project" config user.name 'Meh declarative test'
git -C "$version_project" config user.email 'declarative-test@example.invalid'
git -C "$version_project" add .
git -C "$version_project" commit -qm 'Initial project'
git -C "$version_project" tag v9.8.7
MEH_CACHE_DIR="$tmp/cache" "$mehc" package "$version_project" >"$tmp/version-package.log" 2>&1 || {
	cat "$tmp/version-package.log" >&2
	fail "clean-tag package failed"
}
version_archive="$version_project/dist/version-project-9.8.7-$native_os-$native_arch.tgz"
[ -f "$version_archive" ] || fail "clean-tag package name missing"
export MEH_BUILD_DATE=20261212
identity=9.8.7-$(git -C "$version_project" rev-parse HEAD | cut -c1-8)-$MEH_BUILD_DATE
printf '# changed version fixture\n' >"$version_project/README.md"
MEH_CACHE_DIR="$tmp/cache" "$mehc" package "$version_project" >"$tmp/version-dirty-package.log" 2>&1 || fail "dirty-source package failed"
[ -f "$version_project/dist/version-project-$identity-$native_os-$native_arch.tgz" ] || fail "dirty-source package name missing"

# Apple Silicon can select the supported x86_64 macOS target without an
# external sysroot. This verifies that the package name follows the selected
# target rather than the host.
if [ "$native_os" = darwin ] && [ "$native_arch" = arm64 ]; then
	MEH_CACHE_DIR="$tmp/cache" "$mehc" package --force -T darwin/x86_64 "$version_project" >"$tmp/cross-package.log" 2>&1 || {
		cat "$tmp/cross-package.log" >&2
		fail "cross-target package failed"
	}
	[ -f "$version_project/dist/version-project-$identity-darwin-x86_64.tgz" ] || fail "cross-target package name missing"
fi

MEH_CACHE_DIR="$tmp/cache" "$mehc" clean "$tmp/project" >/dev/null || fail "declarative clean failed"
[ -f "$tmp/project/cleanup.marker" ] || fail "cleanup hook was not run"
[ ! -e "$tmp/project/app" ] || fail "clean retained declared output"

mkdir -p "$tmp/plain"
printf 'fn main() {}\n' >"$tmp/plain/main.meh"
"$mehc" build "$tmp/plain" -o "$tmp/plain/program" --force >/dev/null || fail "plain-directory build regressed"
if  "$mehc" package "$tmp/plain" >"$tmp/plain-package.log" 2>&1; then fail "package without mehkfile succeeded"; fi
grep -q 'packaging requires a mehkfile' "$tmp/plain-package.log" || fail "missing no-mehkfile package diagnostic"
if  "$mehc" plan "$tmp/plain" >"$tmp/plain-plan.log" 2>&1; then fail "plan without mehkfile succeeded"; fi
grep -q 'planning requires a root mehkfile' "$tmp/plain-plan.log" || fail "missing no-mehkfile plan diagnostic"

: >"$tmp/empty-mehkfile"
mkdir -p "$tmp/empty"
mv "$tmp/empty-mehkfile" "$tmp/empty/mehkfile"
"$mehc" build "$tmp/empty" >"$tmp/empty.log" 2>&1 || fail "empty mehkfile failed"
grep -q 'empty mehkfile' "$tmp/empty.log" || fail "empty mehkfile warning missing"

mkdir -p "$tmp/invalid"
cat >"$tmp/invalid/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/acme/invalid")
	b = p.Binary("bad")
	b.Source("missing.meh")
	mehk.AddProject(p)
}
EOF
if  "$mehc" build "$tmp/invalid" >"$tmp/invalid.log" 2>&1; then fail "missing source was accepted"; fi
grep -q 'path does not exist: missing.meh' "$tmp/invalid.log" || fail "missing-source diagnostic absent"
if  "$mehc" plan "$tmp/invalid" >"$tmp/invalid-plan.log" 2>&1; then fail "invalid plan was accepted"; fi
grep -q 'path does not exist: missing.meh' "$tmp/invalid-plan.log" || fail "invalid-plan diagnostic absent"

mkdir -p "$tmp/legacy"
cat >"$tmp/legacy/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.NewProject("example.com/acme/legacy")
	mehk.AddProject(p)
}
EOF
if  "$mehc" build "$tmp/legacy" >"$tmp/legacy.log" 2>&1; then fail "legacy project API was accepted"; fi
grep -q 'NewProject' "$tmp/legacy.log" || fail "legacy API diagnostic absent"

mkdir -p "$tmp/frozen"
cat >"$tmp/frozen/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/acme/frozen")
	p.Asset("missing")
	mehk.AddProject(p)
}
EOF
if  "$mehc" build "$tmp/frozen" >"$tmp/frozen.log" 2>&1; then fail "missing asset was accepted"; fi
grep -q 'path does not exist: missing' "$tmp/frozen.log" || fail "missing-asset diagnostic absent"

mkdir -p "$tmp/old-policy"
cat >"$tmp/old-policy/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/old-policy")
	p.CompileFlags("release", "-O2")
	mehk.AddProject(p)
}
EOF
if  "$mehc" build "$tmp/old-policy" >"$tmp/old-policy.log" 2>&1; then fail "project compile policy was accepted"; fi
grep -q 'CompileFlags' "$tmp/old-policy.log" || fail "project compile-policy diagnostic absent"

mkdir -p "$tmp/unassigned"
cat >"$tmp/unassigned/mehkfile" <<'EOF'
@inc mehk

app:mehk.Project

fn configure()
{
	app.Version("v1.2.3")
}
EOF
if  "$mehc" build "$tmp/unassigned" >"$tmp/unassigned.log" 2>&1; then fail "unassigned project handle was accepted"; fi
grep -q "mehk project 'app' has not been assigned in targets()" "$tmp/unassigned.log" || fail "unassigned project diagnostic absent"

cat >"$tmp/frozen/mehkfile" <<'EOF'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/acme/frozen")
	b = p.Binary("frozen")
	b.Source("main.meh")
	mehk.AddProject(p)
}
fn cleanup()
{
	mehk.Project("example.com/acme/late")
}
EOF
printf 'fn main() {}\n' >"$tmp/frozen/main.meh"
if  "$mehc" clean "$tmp/frozen" >"$tmp/frozen-clean.log" 2>&1; then fail "cleanup mutated frozen plan"; fi
grep -q 'mehk plan is frozen' "$tmp/frozen-clean.log" || fail "frozen-plan diagnostic absent"

# OutputDir declares where the plan keeps the Meh runtime and standard-library
# images it generates, one subdirectory per target.
output_project="$tmp/output-dir"
mkdir "$output_project"
cat >"$output_project/mehkfile" <<'EOF'
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/output")
	b = p.Binary("output")
	b.Source("main.meh")
	p.OutputDir("build")
	mehk.AddProject(p)
}
EOF
printf 'fn main() {}\n' >"$output_project/main.meh"
MEH_CACHE_DIR="$tmp/cache" "$mehc" plan "$output_project" >"$tmp/output-dir.log" 2>&1 || fail "output-dir plan failed"
grep -q 'Library directory: build' "$tmp/output-dir.log" || fail "plan omitted the library directory"
MEH_CACHE_DIR="$tmp/cache" "$mehc" plan --json "$output_project" >"$tmp/output-dir.json" || fail "output-dir JSON plan failed"
grep -q '"outputDirectory":"build"' "$tmp/output-dir.json" || fail "JSON plan omitted the library directory"

# OutputDir is a working directory like Directory, so it must stay relative and
# below the project root.
for case in absolute parent root
do
	if [ "$case" = absolute ]; then
		value=/elsewhere
	elif [ "$case" = parent ]; then
		value=../outside
	else
		value=.
	fi
	mkdir -p "$tmp/output-$case"
	cp "$output_project/main.meh" "$tmp/output-$case/main.meh"
	cat >"$tmp/output-$case/mehkfile" <<EOF
@inc mehk

fn targets()
{
	p = mehk.Project("example.com/acme/output-$case")
	b = p.Binary("output")
	b.Source("main.meh")
	p.OutputDir("$value")
	mehk.AddProject(p)
}
EOF
	if MEH_CACHE_DIR="$tmp/cache" "$mehc" plan "$tmp/output-$case" >"$tmp/output-$case.log" 2>&1; then
		fail "$case OutputDir was accepted"
	fi
	grep -q 'mehk.OutputDir' "$tmp/output-$case.log" || fail "$case OutputDir diagnostic absent"
done

# A freestanding kernel declares its linker script, entry and formats, and
# deploys from after(), which only accepts plan-declared directories.
kernel_project="$tmp/kernel-project"
mkdir "$kernel_project"
cp "$root/tests/toolchain/fixtures/freestanding/kernel.meh" "$kernel_project/kernel.meh"
cp "$root/tests/toolchain/fixtures/freestanding/start.S" "$kernel_project/start.S"
cp "$root/tests/toolchain/fixtures/freestanding/kernel.ld" "$kernel_project/kernel.ld"
printf 'arm_64bit=1\nkernel=kernel8.img\n' >"$kernel_project/config.txt"
cat >"$kernel_project/mehkfile" <<'EOF'
@inc mehk

app:mehk.Project

fn targets()
{
	app = mehk.Project("example.com/acme/kernel")
	k = app.Binary("kernel")
	k.Source("kernel.meh")
	k.Kernel("kernel.ld", "_start", "elf,raw")
	app.Directory("build")
	mehk.AddProject(app)
}

fn after()
{
	mehk.RemoveTree("build")
	mehk.Mkdir("build/sd")
	mehk.Copy("kernel.img", "build/sd/kernel8.img")
	mehk.Copy("config.txt", "build/sd/config.txt")
}
EOF
MEH_CACHE_DIR="$tmp/cache" "$mehc" plan "$kernel_project" >"$tmp/kernel-plan.log" || {
	cat "$tmp/kernel-plan.log" >&2
	fail "kernel plan failed"
}
grep -q 'Target: aarch64-none-elf (declared)' "$tmp/kernel-plan.log" || fail "kernel target triple missing"
grep -q 'Kernel: entry _start, script .*kernel.ld, format elf,raw' "$tmp/kernel-plan.log" || fail "kernel policy missing"
[ ! -e "$kernel_project/build" ] || fail "plan ran after()"
[ ! -e "$kernel_project/kernel.elf" ] || fail "plan built a kernel"

if MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$kernel_project" >"$tmp/kernel-build.log" 2>&1; then
	[ -s "$kernel_project/kernel.elf" ] || fail "kernel ELF missing"
	[ -s "$kernel_project/kernel.img" ] || fail "kernel raw image missing"
	[ -s "$kernel_project/build/sd/kernel8.img" ] || fail "after() did not stage the raw image"
	[ -s "$kernel_project/build/sd/config.txt" ] || fail "after() did not stage config.txt"
	# A second build refreshes the outputs without --force.
	MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$kernel_project" >"$tmp/kernel-rebuild.log" 2>&1 || fail "repeated kernel build failed"
	[ -s "$kernel_project/build/sd/kernel8.img" ] || fail "repeated after() did not stage the raw image"

	mkdir -p "$tmp/kernel-unsafe/src"
	cat >"$tmp/kernel-unsafe/mehkfile" <<'EOF'
@inc mehk

app:mehk.Project

fn targets()
{
	app = mehk.Project("example.com/acme/unsafe")
	app.Directory("build")
	mehk.AddProject(app)
}

fn after()
{
	mehk.RemoveTree("src")
}
EOF
	if MEH_CACHE_DIR="$tmp/cache" "$mehc" build "$tmp/kernel-unsafe" >"$tmp/kernel-unsafe.log" 2>&1; then
		fail "undeclared RemoveTree was accepted"
	fi
	grep -q 'not a declared mehk.Directory' "$tmp/kernel-unsafe.log" || fail "undeclared-directory diagnostic absent"

	MEH_CACHE_DIR="$tmp/cache" "$mehc" clean "$kernel_project" >"$tmp/kernel-clean.log" 2>&1 || fail "kernel clean failed"
	[ ! -e "$kernel_project/kernel.elf" ] || fail "clean kept the kernel ELF"
	[ ! -e "$kernel_project/kernel.img" ] || fail "clean kept the kernel image"
	[ ! -e "$kernel_project/build" ] || fail "clean kept the declared directory"
else
	if grep -q 'install LLVM/LLD' "$tmp/kernel-build.log"; then
		echo "declarative kernel: skipped (LLVM/LLD unavailable)"
	else
		cat "$tmp/kernel-build.log" >&2
		fail "declarative kernel build failed"
	fi
fi

echo "declarative mehk: ok"
