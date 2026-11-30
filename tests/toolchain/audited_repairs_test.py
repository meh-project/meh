#!/usr/bin/env python3
"""Exercise link policy, package modes, publication and version boundaries."""
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile

root = Path(__file__).resolve().parents[2]
compiler = Path(sys.argv[1]).resolve()

with tempfile.TemporaryDirectory(prefix="meh-repairs-") as temporary:
    work = Path(temporary)
    env = dict(os.environ, MEH_CACHE_DIR=str(work / "cache"))

    def run(args, ok=True, cwd=None):
        result = subprocess.run([str(x) for x in args], env=env, cwd=cwd,
                                text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=240)
        if (result.returncode == 0) != ok:
            raise AssertionError(f"{args}: exit {result.returncode}\n{result.stdout}")
        return result.stdout

    def meh(*args, ok=True):
        return run([compiler, *args, "--stdlib", root / "stdlib"], ok=ok)

    project = work / "project"
    project.mkdir()
    (project / "main.meh").write_text('fn main() { println("repaired") }\n')
    (project / "script.sh").write_text('#!/bin/sh\nprintf "script works\\n"\n')
    (project / "script.sh").chmod(0o751)
    (project / "asset.txt").write_text("ordinary asset\n")
    (project / "asset-link.txt").symlink_to("asset.txt")

    def plan(rpath):
        (project / "mehkfile").write_text(f'''@inc mehk
fn targets()
{{
 p = mehk.Project("local/repair")
 b = p.Binary("app")
 b.Source("main.meh")
 b.LinkFlags("release", "-Wl,-rpath,{rpath}")
 p.Asset("script.sh")
 p.Asset("asset.txt")
 p.Asset("asset-link.txt")
 p.Package("tgz")
 mehk.AddProject(p)
}}
''')

    if platform.system() == "Darwin":
        plan("/tmp/meh-before")
        meh("build", project)
        plan("/tmp/meh-after")
        meh("build", project)
        commands = run(["otool", "-l", project / "app"])
        assert "/tmp/meh-after" in commands and "/tmp/meh-before" not in commands
        meh("build", project / "main.meh", "--static", "-o", work / "static")
        assert run([work / "static"]).strip() == "repaired"
        assert "libmeh" not in run(["otool", "-L", work / "static"])
        library = work / "library"
        library.mkdir()
        (library / "lib.meh").write_text('@mod sample\n@link darwin z\nfn Value() int64 { ret 7 }\n')
        (library / "mehkfile").write_text('''@inc mehk
fn targets() { p = mehk.Project("local/library")
 b = p.SharedLibrary("sample")
 b.Source("lib.meh")
 b.LinkFlags("release", "-Wl,-rpath,/tmp/meh-library")
 mehk.AddProject(p) }
''')
        output = meh("build", library, "-v")
        assert "-lz" in output and "-nostdlib++" in output, output
        dylib = next(library.glob("*sample*dylib"))
        assert "/tmp/meh-library" in run(["otool", "-l", dylib])
        assert "libc++" not in run(["otool", "-L", dylib])

        # A shared library's full basename, including its suffix, is its
        # install-name identity even when both outputs share a cache stem.
        meh("build", library, "-o", work / "identity.dylib")
        meh("build", library, "-o", work / "identity.so")
        assert "@rpath/identity.so" in run(["otool", "-D", work / "identity.so"])

        # Re-sign a disposable selected image to change its bytes without
        # changing its path, compiler version or ABI.
        images = work / "images"
        images.mkdir()
        for name in ("libmeh_runtime.dylib", "libmeh_std.dylib"):
            shutil.copy2(compiler.parent / name, images / name)
        previous_path = env.get("LIBRARY_PATH")
        env["LIBRARY_PATH"] = str(images)
        image_app = work / "image-app"
        meh("build", project / "main.meh", "-o", image_app)
        assert "up to date (cached)" in meh("build", project / "main.meh", "-o", image_app)
        run(["codesign", "--force", "--sign", "-", "--identifier", "meh.cache.repaired",
             images / "libmeh_std.dylib"])
        assert "up to date (cached)" not in meh("build", project / "main.meh", "-o", image_app)
        assert run([image_app]).strip() == "repaired"
        if previous_path is None:
            del env["LIBRARY_PATH"]
        else:
            env["LIBRARY_PATH"] = previous_path
    else:
        plan("/tmp/meh-after")

    archive = work / "app.tgz"
    meh("package", project, "-o", archive)
    extracted = work / "extracted"
    with tarfile.open(archive) as package:
        members = package.getmembers()
        binary = next(m for m in members if m.name.endswith("/bin/app"))
        script = next(m for m in members if m.name.endswith("/script.sh"))
        asset = next(m for m in members if m.name.endswith("/asset.txt"))
        assert binary.mode & 0o111 and script.mode == 0o751
        assert not asset.mode & 0o111
        linked_asset = next(m for m in members if m.name.endswith("/asset-link.txt"))
        assert not linked_asset.mode & 0o111
        package.extractall(extracted, filter="data")
    assert run([extracted / binary.name]).strip() == "repaired"
    assert run([extracted / script.name]).strip() == "script works"

    prefix = work / "prefix"
    (prefix / "bin").mkdir(parents=True)
    (prefix / "bin/app").write_text("previous\n")
    (prefix / "share").write_text("blocked\n")
    meh("install", project, "--prefix", prefix, ok=False)
    assert (prefix / "bin/app").read_text() == "previous\n"
    assert not (prefix / "lib/libmeh_runtime.dylib").exists()

    for target in ("wasi/wasm32", "wasi/wasm64"):
        output = meh("build", project / "main.meh", "-T", target,
                     "--static-runtime", "--static-stdlib", "-o", work / "wasm", ok=False)
        assert "runtime operations" in output and "IR-only" in output, output

    # Compile the actual comparison helpers, with a development compiler identity.
    manifest = (root / "mehc/build/modules/module_manifest.meh").read_text()
    manifest = manifest[manifest.index("fn moduleVersionNumber"):manifest.index("fn parseModuleManifest")]
    resolver = (root / "mehc/build/modules/module_resolver.meh").read_text()
    resolver = resolver[resolver.index("fn moduleConstraintMatches"):resolver.index("fn moduleSatisfies")]
    types = (root / "mehc/compiler/a_types.meh").read_text()
    sort = types[types.index("fn SortStrings"):types.index("// validUtf8")]
    source = work / "versions.meh"
    source.write_text('@inc strings\n' + manifest + resolver + sort + '''
fn compilerVersion() string { ret "dev-dirty" }
fn main()
{
 println(moduleMehCompatible("v100"))
 println(moduleMehCompatible("v1"))
 println(moduleMehCompatible("=v1.0.0"))
 println(moduleVersionCompare("v9223372036854775808.0.0", "v9223372036854775809.0.0"))
 println(moduleVersionCompare("v1.0.0-9223372036854775808", "v1.0.0-9223372036854775809"))
 println(moduleVersionCompare("v1.0.0+one", "v1.0.0+two"))
}
''')
    meh("build", source, "-o", work / "versions")
    assert run([work / "versions"]).splitlines() == ["false", "true", "false", "-1", "-1", "0"]

print("audited_repairs_test: ok")
