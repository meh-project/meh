#!/usr/bin/env python3
"""Regress late exact pins, abandoned edges and unused alias validation."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
compiler = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="meh-graph-") as temporary:
    work = Path(temporary)
    env = dict(os.environ, MEH_CACHE_DIR=str(work / "cache"),
               MEH_MODULE_STATIC_BASE="https://localhost:1", GIT_CONFIG_COUNT="1",
               GIT_CONFIG_KEY_0="url.file://" + str(work / "repos") + "/.insteadOf",
               GIT_CONFIG_VALUE_0="https://example.com/")

    def git(path, *args):
        subprocess.run(["git", "-C", str(path), *args], check=True,
                       capture_output=True, timeout=30)

    def release(name, version, requirement=""):
        path = work / "repos/acme" / name
        path.mkdir(parents=True, exist_ok=True)
        if not (path / ".git").exists():
            git(path, "init", "-q")
        (path / "meh.mod").write_text(f"module example.com/acme/{name}\nmeh v1\n" + requirement)
        (path / (name + ".meh")).write_text(
            f'@mod {name}\nfn {name.title()}() string {{ ret "{name}" }}\n')
        git(path, "add", ".")
        git(path, "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
            "commit", "-qm", version)
        git(path, "tag", version)

    release("old", "v1.0.0")
    release("alpha", "v1.0.0")
    release("alpha", "v1.1.0", "req example.com/acme/old v1\n")
    release("selector", "v1.0.0", "req example.com/acme/alpha =v1.0.0\n")
    project = work / "app"
    project.mkdir()
    manifest = project / "meh.mod"
    manifest.write_text("module example.com/acme/app\nmeh v1\n"
                        "req example.com/acme/alpha v1\nreq example.com/acme/selector v1\n")
    (project / "main.meh").write_text("@inc example.com/acme/alpha\n"
                                      "@inc example.com/acme/selector\n"
                                      "fn main() { println(alpha.Alpha()) }\n")

    # Observe real discovery calls, including retries, without a network server.
    wrapper = work / "tools"
    wrapper.mkdir()
    curl = shutil.which("curl")
    assert curl
    (wrapper / "curl").write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$MODULE_REQUESTS"\n'
                                  'exec "' + curl + '" "$@"\n')
    (wrapper / "curl").chmod(0o755)
    env.update(PATH=str(wrapper) + os.pathsep + env["PATH"],
               MODULE_REQUESTS=str(work / "requests"))

    def run(action, *args):
        return subprocess.run([str(compiler), action, str(project), "--stdlib",
                               str(root / "stdlib"), *map(str, args)], env=env,
                              capture_output=True, text=True, timeout=120)

    result = run("build", "-o", project / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    lock = (project / "meh.lock").read_text()
    assert "alpha =v1.0.0 sha256:" in lock, lock
    assert "example.com/acme/old " not in lock, "abandoned dependency remains: " + lock
    requests = (work / "requests").read_text()
    assert requests.count("example.com/acme/alpha/manifest.json") == 1, requests

    before = manifest.read_text()
    manifest.write_text(before.replace("alpha v1", "alpha =v1.1.0"))
    failed = run("build", "-o", project / "bin", "-F")
    assert failed.returncode != 0 and "incompatible requirements" in failed.stderr, failed.stderr
    assert (project / "meh.lock").read_text() == lock

    manifest.write_text(before + "alias example.com/acme/unused ../invalid\n")
    invalid = work / "invalid"
    invalid.mkdir()
    (invalid / "meh.mod").write_text("module example.com/acme/wrong\nmeh v1\n")
    for action in ("build", "check"):
        failed = run(action)
        assert failed.returncode != 0 and "alias identity mismatch" in failed.stderr, failed.stderr

    # A compressor can fail after creating its output. Neither that temporary
    # file nor a partial distribution may survive.
    failures = work / "failure-temp"
    failures.mkdir()
    (wrapper / "gzip").write_text('#!/bin/sh\nprintf partial > "$3.gz"\nexit 1\n')
    (wrapper / "gzip").chmod(0o755)
    failed = subprocess.run([str(compiler), "dist", str(work / "repos/acme/alpha")],
                            env=dict(env, TMPDIR=str(failures)),
                            capture_output=True, text=True, timeout=30)
    assert failed.returncode != 0 and "could not compress" in failed.stderr, failed.stderr
    assert not list(failures.glob("meh-dist-*")), list(failures.iterdir())
    assert not list((work / "repos/acme/alpha/dist").iterdir())

print("module_graph_test: ok")
