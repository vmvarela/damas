#!/usr/bin/env python3
"""Native tests and executable verification for the isolated compact Zig POC."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
POC = ROOT / "poc/zig-compact"
GOLDEN = """opening-english:10:13:0:31:134
opening-spanish:10:13:0:31:134
forced-capture:9:27:2:99999:1
flying-king:18:31:1:99997:13
promotion:27:30:0:99999:2
stalemate:8:17:1:0:1
draw-clock:18:21:0:0:0"""

with tempfile.TemporaryDirectory(prefix="compact-zig-") as tmp:
    work = Path(tmp)
    reference = work / "reference"
    shutil.copytree(ROOT / "src/core", reference)
    shutil.copy2(POC / "reference.zig", reference / "poc_reference.zig")
    env = os.environ.copy()
    env.setdefault("ZIG_GLOBAL_CACHE_DIR", str(work / "global-cache"))
    def zig(*args):
        subprocess.run(["zig", *args], cwd=ROOT, env=env, check=True)
    zig("fmt", "--check", str(POC))
    zig("test", "-O", "ReleaseSafe", "--dep", "reference",
        f"-Mroot={POC / 'tests.zig'}", f"-Mreference={reference / 'poc_reference.zig'}")
    binary = work / ("compact.exe" if os.name == "nt" else "compact")
    zig("build-exe", "-O", "ReleaseFast", "-fstrip", f"-femit-bin={binary}", str(POC / "main.zig"))
    for args, expected in (([], GOLDEN), (["--bench", "1"], "BENCH:3573")):
        actual = subprocess.check_output([str(binary), *args], cwd=ROOT, env=env, stderr=subprocess.STDOUT, text=True)
        if actual.strip() != expected:
            raise RuntimeError(actual)
    print("Seven golden cases and BENCH:3573 passed")
