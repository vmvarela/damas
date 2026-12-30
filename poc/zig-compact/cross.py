#!/usr/bin/env python3
"""Verify cross-linked file formats, not execution on the target."""
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
POC = ROOT / "poc/zig-compact"
TARGETS = {
    "aarch64-linux-gnu": ("ELF", "aarch64"),
    "aarch64-macos": ("Mach-O", "arm64"),
    "x86_64-windows-gnu": ("PE32+", "x86-64"),
}
results = {}
with tempfile.TemporaryDirectory(prefix="compact-cross-") as tmp:
    work = Path(tmp)
    for target, markers in TARGETS.items():
        binary = work / ("compact.exe" if "windows" in target else "compact")
        binary.unlink(missing_ok=True)
        cmd = ["zig", "build-exe", "-O", "ReleaseFast", "-fstrip", "-target", target,
               f"-femit-bin={binary}", "--cache-dir", str(work / "local"),
               "--global-cache-dir", str(work / "global"), str(POC / "main.zig")]
        run = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=300)
        result = {"exit": run.returncode, "diagnostics": run.stdout + run.stderr}
        if run.returncode == 0 and binary.is_file():
            artifact = subprocess.check_output(["file", "-b", binary], text=True).strip()
            result.update(artifact=artifact, size_bytes=binary.stat().st_size)
            if not all(marker in artifact for marker in markers):
                raise RuntimeError(f"{target}: {artifact}")
        else:
            raise RuntimeError(f"{target}: {result}")
        results[target] = result
        print(target, result["artifact"], flush=True)
(POC / "portability.json").write_text(json.dumps(results, indent=2) + "\n")
