#!/usr/bin/env python3
"""Verify the pinned Blood release on its native OS, without installing globally."""
import hashlib
import os
from pathlib import Path
import platform
import subprocess
import tarfile
import tempfile
import urllib.request
import zipfile

VERSION = "0.0.26"
ASSETS = {
    ("Linux", "x86_64"): ("linux-x86_64.tar.gz", "48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6"),
    ("Linux", "aarch64"): ("linux-arm64.tar.gz", "5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870"),
    ("Darwin", "arm64"): ("macos-arm64.tar.gz", "d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028"),
    ("Windows", "AMD64"): ("windows-x86_64.zip", "99ce754484151e748bb0a02d67c5e2889c25ba56f1b1a805a28bc4d96d3f3cbb"),
}
ROOT = Path(__file__).resolve().parent


def windows_env(env):
    # GitHub's Windows image includes Visual Studio, but its SDK/library
    # environment is initialized by vcvars64.bat and not by a normal shell.
    vswhere = Path(env["ProgramFiles(x86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
    vs = subprocess.check_output([str(vswhere), "-latest", "-products", "*",
        "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
        "-property", "installationPath"], text=True).strip()
    batch = Path(vs) / "VC/Auxiliary/Build/vcvars64.bat"
    lines = subprocess.check_output(f'call "{batch}" >nul && set', shell=True, text=True)
    for line in lines.splitlines():
        if "=" in line and not line.startswith("="):
            key, value = line.split("=", 1)
            env[key.upper()] = value


def main():
    system = platform.system()
    suffix, digest = ASSETS[(system, platform.machine())]
    name = f"blood-{VERSION}-{suffix}"
    with tempfile.TemporaryDirectory(prefix="blood-native-") as tmp:
        base = Path(tmp)
        archive = base / name
        urllib.request.urlretrieve(f"https://github.com/anomalyco/blood/releases/download/v{VERSION}/{name}", archive)
        with archive.open("rb") as f:
            actual = hashlib.file_digest(f, "sha256").hexdigest()
        if actual != digest:
            raise RuntimeError("Blood release digest mismatch")
        if suffix.endswith(".zip"):
            with zipfile.ZipFile(archive) as z:
                z.extractall(base)
        else:
            with tarfile.open(archive) as t:
                t.extractall(base, filter="data")
        exe = next(p for p in base.rglob("blood.exe" if system == "Windows" else "blood") if p.is_file())
        env = os.environ.copy()
        env["BLOOD_DB"] = str(base / "store")
        env["BLOOD_CPU"] = "generic"
        if system == "Windows":
            windows_env(env)
        def run(*args):
            subprocess.run([str(exe), *args], cwd=ROOT, env=env, check=True)
        run("--version")
        run("test", "--all-reaching", "--release")
        run("check")
        run("lint")
        output = base / ("damas.exe" if system == "Windows" else "damas")
        run("build", "--release", "--opt=3", "-o", str(output))
        result = subprocess.check_output([str(output), "--bench", "1"], env=env, text=True)
        if result.strip() != "BENCH:3573":
            raise RuntimeError(result)
        print(result.strip())


if __name__ == "__main__":
    main()
