#!/usr/bin/env python3
"""Inject publication/rollback failures around the actual transaction helper."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
compiler = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="meh-publication-") as temporary:
    work = Path(temporary)
    source = (root / "mehc/build/modules/module_publication.meh").read_text().replace("@mod mehc", "@inc strings\n@inc io")
    resolver = (root / "mehc/build/modules/module_resolver.meh").read_text()
    atomic = resolver[resolver.index("fn atomicModuleFile"):resolver.index("fn moduleLockText")]
    cache = (root / "mehc/build/cache/build_cache.meh").read_text()
    staging = cache[cache.index("fn writeArtifactFile("):cache.index("fn cachedOutputMatches(")]
    source = (source + atomic + staging).replace("os.Rename(", "testRename(")
    source += '''
fn diagnosticMessage(message:string) { eprintln(message) }
fn testRename(source:string, destination:string) error
{
 mode, _ = os.Getenv("PUBLICATION_MODE")
 if strings.HasSuffix(destination, "/DONE") and mode == "done-fails" { ret error("injected completion marker failure") }
 if strings.Contains(source, "second.cache-tmp-") and mode != "success" and mode != "done-fails" { ret error("injected publication failure") }
 if strings.Contains(source, "first.cache-tmp-") and mode == "interrupt"
 {
  result = os.Rename(source, destination)
  if result != nil { ret result }
  exit(42)
 }
 if strings.Contains(source, ".tmp-") and mode == "rollback-fails" { ret error("injected rollback failure") }
 ret os.Rename(source, destination)
}
fn main()
{
 dir, _ = os.Getenv("PUBLICATION_DIR")
 first, err = publicationInput(dir + "/first")
 if len(err) > 0 { println(err); exit(1) }
 second, err = publicationInput(dir + "/second")
 if len(err) > 0 { println(err); exit(1) }
 first.content = "new first"
 second.content = "new second"
 mode, _ = os.Getenv("PUBLICATION_MODE")
 if mode == "changed" or mode == "created" { os.Writefile(dir + "/first", "concurrent edit") }
 result = publishFiles(dir + "/pending", [first, second])
 println(result)
}
'''
    (work / "test.meh").write_text(source)
    env = dict(os.environ, MEH_CACHE_DIR=str(work / "cache"))
    build = subprocess.run([str(compiler), "build", str(work / "test.meh"),
                            "--stdlib", str(root / "stdlib"), "--static-runtime", "--static-stdlib",
                            "-o", str(work / "test")],
                           env=env, text=True, capture_output=True, timeout=240)
    assert build.returncode == 0, build.stdout + build.stderr
    for mode in ("success", "failure", "absent", "changed", "created", "rollback-fails", "interrupt", "done-fails"):
        case = work / mode
        case.mkdir()
        if mode not in ("absent", "created"):
            (case / "first").write_text("old first")
            (case / "first").chmod(0o751)
        (case / "second").write_text("old second")
        result = subprocess.run([str(work / "test")],
                                env=dict(env, PUBLICATION_MODE=mode, PUBLICATION_DIR=str(case)),
                                text=True, capture_output=True, timeout=30)
        assert result.returncode == (42 if mode == "interrupt" else 0), mode + ": " + result.stdout + result.stderr
        if mode == "success":
            assert (case / "first").read_text() == "new first"
            assert (case / "second").read_text() == "new second"
        else:
            assert (case / "second").read_text() == "old second"
            if mode == "absent":
                assert not (case / "first").exists()
            elif mode in ("changed", "created"):
                assert (case / "first").read_text() == "concurrent edit"
                assert "inputs changed" in result.stdout
            elif mode in ("rollback-fails", "interrupt"):
                assert (case / "first").read_text() == "new first"
                assert (case / "pending/0.old").read_text() == "old first"
                assert (case / "pending/READY").exists()
                if mode == "rollback-fails":
                    assert "rollback failed" in result.stdout and ".old backups" in result.stdout
            else:
                assert (case / "first").read_text() == "old first"
                assert (case / "first").stat().st_mode & 0o777 == 0o751
        assert (case / "pending").exists() == (mode in ("rollback-fails", "interrupt", "done-fails"))

    dangling = work / "dangling"
    dangling.mkdir()
    (dangling / "first").symlink_to("missing")
    (dangling / "second").write_text("old second")
    failed = subprocess.run([str(work / "test")],
                            env=dict(env, PUBLICATION_MODE="success", PUBLICATION_DIR=str(dangling)),
                            text=True, capture_output=True, timeout=30)
    assert failed.returncode == 1 and "regular file" in failed.stdout, failed.stdout
    assert (dangling / "first").is_symlink()
    assert (dangling / "second").read_text() == "old second"
print("module_publication_test: ok")
