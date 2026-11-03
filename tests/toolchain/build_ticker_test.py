#!/usr/bin/env python3
"""Check interactive build progress and plain output with a real terminal."""

import os
import pty
import re
import select
import subprocess
import sys
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
COMPILER = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "mehc/mehc"
FRAMES = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"


def run(args, env, terminal):
	if not terminal:
		result = subprocess.run(args, env=env, stdout=subprocess.PIPE,
			stderr=subprocess.STDOUT, timeout=120, check=False)
		return result.returncode, result.stdout.decode(errors="replace")
	master, slave = pty.openpty()
	try:
		proc = subprocess.Popen(args, env=env, stdin=subprocess.DEVNULL,
			stdout=slave, stderr=slave)
	finally:
		os.close(slave)
	output = bytearray()
	try:
		while True:
			ready, _, _ = select.select([master], [], [], 120)
			if not ready:
				proc.kill()
				raise AssertionError("build timed out")
			try:
				chunk = os.read(master, 65536)
			except OSError:
				break
			if not chunk:
				break
			output.extend(chunk)
	finally:
		os.close(master)
	return proc.wait(timeout=10), output.decode(errors="replace")


def check(condition, message, output):
	if not condition:
		raise AssertionError(f"{message}:\n{output[-4000:]}")


with tempfile.TemporaryDirectory(prefix="meh-build-ticker-") as temp:
	root = Path(temp)
	source = root / "ticker.meh"
	source.write_text("\n".join(
		[f"fn helper{i}(x:int64) int64 {{ ret x + {i} }}" for i in range(1800)]
		+ ["fn main() { println(helper0(1)) }"]
	) + "\n")
	env = os.environ.copy()
	env["MEH_CACHE_DIR"] = str(root / "cache")
	env["MEH_RUNTIME"] = str(Path(os.environ.get("MEH_BOOTSTRAP_ROOT", ROOT.parent / "meh-bootstrap")) / "v0/runtime/meh_runtime.cpp")
	output = root / "ticker"
	command = [str(COMPILER), "build", str(source), "-o", str(output), "--force"]

	status, tty = run(command, env, True)
	check(status == 0, "interactive build failed", tty)
	frames = set(re.findall(r"\r\x1b\[2K([" + FRAMES + r"])", tty))
	check(len(frames) >= 2, "expected multiple Braille frames", tty)
	for phase in ("generating LLVM IR", "optimising LLVM IR", "generating native object",
		"preparing runtime", "compiling native sources", "linking"):
		line = f"BUILD {output}: {phase}"
		check(tty.count(line) == 1, f"build phase was missing or repeated: {phase}", tty)
	check("BUILD SUCCEEDED:" in tty, "missing clean success line", tty)
	check(re.search(r"(?:^|\n|\r\x1b\[2K)BUILD SUCCEEDED:", tty) is not None,
		"success line was joined to progress", tty)

	status, failed = run([str(COMPILER), "build", str(root / "missing.meh")], env, True)
	check(status != 0, "missing source succeeded", failed)
	check(re.search(r"(?:^|\n|\r\x1b\[2K)BUILD FAILED:", failed) is not None,
		"failure line was joined to progress", failed)

	status, verbose = run(command + ["--verbose"], env, True)
	check(status == 0 and "BUILD SUCCEEDED:" in verbose, "verbose build failed", verbose)
	check(not any(frame in verbose for frame in FRAMES), "verbose build animated", verbose)

	status, quiet = run([str(COMPILER), "build", "--quiet", str(source), "-o", str(output)], env, True)
	check(status == 0 and not quiet.strip(), "quiet build printed progress", quiet)

	status, plain = run(command, env, False)
	check(status == 0 and "BUILD SUCCEEDED:" in plain, "redirected build failed", plain)
	check("\x1b[" not in plain and not any(frame in plain for frame in FRAMES),
		"redirected build animated", plain)

print("build_ticker_test: ok")
