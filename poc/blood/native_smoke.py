#!/usr/bin/env python3
"""Verify pinned Blood or Odin releases on their native OS, without installing globally."""
import hashlib
import os
from pathlib import Path
import platform
import subprocess
import sys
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
ODIN_VERSION = "dev-2026-12a"
ODIN_ASSETS = {
    ("Linux", "x86_64"): ("linux-amd64", "tar.gz", "891edd28dd430925b1d22de0d73e731eb9a74d049bf16ee50244e970b94c00c3"),
    ("Linux", "aarch64"): ("linux-arm64", "tar.gz", "f63eb955fb6b896ef45e32cd0107a0a5377aefd90f275f3fb3ab3fcaef9a72e3"),
    ("Darwin", "arm64"): ("macos-arm64", "tar.gz", "01f5c5149b86472ada5637d78bd8f21d65ff33c50039516bcc6358f321c138a1"),
    ("Windows", "AMD64"): ("windows-amd64", "zip", "d5553b2200d810cdaf8b0a5bb9926a9b69d5626e7d857640327395a8045400d3"),
}
ROOT = Path(__file__).resolve().parent


def windows_env(env):
    # GitHub's Windows image includes Visual Studio, but its SDK/library
    # environment is initialized by vcvars64.bat and not by a normal shell.
    vswhere = Path(env["PROGRAMFILES(X86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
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
    language = sys.argv[1] if len(sys.argv) > 1 else "blood"
    if language not in ("blood", "odin"):
        raise ValueError(f"unknown language: {language}")
    system = platform.system()
    host = (system, platform.machine())
    if language == "blood":
        suffix, digest = ASSETS[host]
        name = f"blood-{VERSION}-{suffix}"
        url = f"https://github.com/anomalyco/blood/releases/download/v{VERSION}/{name}"
    else:
        suffix, extension, digest = ODIN_ASSETS[host]
        name = f"odin-{suffix}-{ODIN_VERSION}-christmas.{extension}"
        url = f"https://github.com/odin-lang/Odin/releases/download/{ODIN_VERSION}/{name}"
    with tempfile.TemporaryDirectory(prefix=f"{language}-native-") as tmp:
        base = Path(tmp)
        archive = base / name
        urllib.request.urlretrieve(url, archive)
        with archive.open("rb") as f:
            actual = hashlib.file_digest(f, "sha256").hexdigest()
        if actual != digest:
            raise RuntimeError(f"{language} release digest mismatch")
        if name.endswith(".zip"):
            with zipfile.ZipFile(archive) as z:
                z.extractall(base)
        else:
            with tarfile.open(archive) as t:
                t.extractall(base, filter="data")
        exe_name = language + (".exe" if system == "Windows" else "")
        exe = next(p for p in base.rglob(exe_name) if p.is_file())
        env = os.environ.copy()
        env["BLOOD_DB"] = str(base / "store")
        env["BLOOD_CPU"] = "generic"
        if system == "Windows":
            windows_env(env)
        cwd = ROOT if language == "blood" else ROOT.parent / "odin"
        def run(*args):
            subprocess.run([str(exe), *args], cwd=cwd, env=env, check=True)
        output = base / ("damas.exe" if system == "Windows" else "damas")
        if language == "blood":
            run("--version")
            run("test", "--all-reaching", "--release")
            run("check")
            run("lint")
            run("build", "--release", "--opt=3", "-o", str(output))
        else:
            run("version")
            run("check", ".", "-vet")
            run("test", ".", "-o:speed", "-vet", f"-out:{base / 'tests'}")
            run("build", ".", "-o:speed", f"-out:{output}")
        result = subprocess.check_output([str(output), "--bench", "1"], env=env, text=True)
        if result.strip() != "BENCH:3573":
            raise RuntimeError(result)
        print(result.strip())


if __name__ == "__main__":
    main()
