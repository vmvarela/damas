#!/usr/bin/env python3
"""Verify pinned Blood, Odin or D releases on their native OS, without installing globally."""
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
LDC_VERSION = "1.43.0"
LDC_ASSETS = {
    ("Linux", "x86_64"): ("linux-x86_64.tar.xz", "35805db60f47fd1a162b2035da84d96beec37e6d1e7b1edf60498a90acfaedce"),
    ("Linux", "aarch64"): ("linux-aarch64.tar.xz", "f2b24edc254d4b9944234f641de3c4b3a36d5752639ec30cb2bbe122931b2283"),
    ("Darwin", "arm64"): ("osx-arm64.tar.xz", "5e332349c784d4e0b1c4622284803880f89d97ef1ef97c6b25aa4d6b094c5fed"),
    ("Windows", "AMD64"): ("windows-x64.7z", "60ae3d5e34287aa25433c7550520060a52f9f212e3d5ff6472a9067d8d17e47e"),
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
    if language not in ("blood", "odin", "d"):
        raise ValueError(f"unknown language: {language}")
    system = platform.system()
    host = (system, platform.machine())
    if language == "blood":
        suffix, digest = ASSETS[host]
        name = f"blood-{VERSION}-{suffix}"
        url = f"https://github.com/anomalyco/blood/releases/download/v{VERSION}/{name}"
    elif language == "odin":
        suffix, extension, digest = ODIN_ASSETS[host]
        name = f"odin-{suffix}-{ODIN_VERSION}-christmas.{extension}"
        url = f"https://github.com/odin-lang/Odin/releases/download/{ODIN_VERSION}/{name}"
    else:
        suffix, digest = LDC_ASSETS[host]
        name = f"ldc2-{LDC_VERSION}-{suffix}"
        url = f"https://github.com/ldc-developers/ldc/releases/download/v{LDC_VERSION}/{name}"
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
        elif name.endswith(".7z"):
            subprocess.run(["7z", "x", str(archive), f"-o{base}", "-y"], check=True)
        else:
            with tarfile.open(archive) as t:
                t.extractall(base, filter="data")
        exe_name = ("ldc2" if language == "d" else language) + (".exe" if system == "Windows" else "")
        exe = next(p for p in base.rglob(exe_name) if p.is_file())
        env = os.environ.copy()
        env["BLOOD_DB"] = str(base / "store")
        env["BLOOD_CPU"] = "generic"
        if system == "Windows":
            windows_env(env)
        cwd = ROOT if language == "blood" else ROOT.parent / language
        def run(*args):
            subprocess.run([str(exe), *args], cwd=cwd, env=env, check=True)
        output = base / ("damas.exe" if system == "Windows" else "damas")
        if language == "blood":
            run("--version")
            run("test", "--all-reaching", "--release")
            run("check")
            run("lint")
            run("build", "--release", "--opt=3", "-o", str(output))
        elif language == "odin":
            run("version")
            run("check", ".", "-vet")
            run("test", ".", "-o:speed", "-vet", f"-out:{base / 'tests'}")
            run("build", ".", "-o:speed", f"-out:{output}")
        else:
            run("--version")
            files = ("rules.d", "search.d", "main.d")
            test_bin = base / ("tests.exe" if system == "Windows" else "tests")
            run("-unittest", "-O3", "-boundscheck=on", f"-of={test_bin}", *files, "core_test.d")
            subprocess.run([str(test_bin)], env=env, check=True)
            run("-O3", "-release", "-boundscheck=on", f"-of={output}", *files)
        result = subprocess.check_output([str(output), "--bench", "1"], env=env, text=True)
        if result.strip() != "BENCH:3573":
            raise RuntimeError(result)
        print(result.strip())


if __name__ == "__main__":
    main()
