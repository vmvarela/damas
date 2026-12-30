#!/usr/bin/env python3
"""Attempt actual linked cross builds; success does not imply execution."""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

from benchmark import ROOT, LANGUAGES

TARGETS = {
    # (Zig target, Nim OS, Go GOOS, CPU for Nim/Go, LLVM triple)
    "linux-arm64": ("aarch64-linux-gnu", "linux", "linux", "arm64", "aarch64-unknown-linux-gnu"),
    "macos-arm64": ("aarch64-macos", "macosx", "darwin", "arm64", "aarch64-apple-darwin"),
    "windows-amd64": ("x86_64-windows-gnu", "windows", "windows", "amd64", "x86_64-pc-windows-msvc"),
}

def odin_cross(tools, path, target, zt, cwd, env):
    odin_target = {"linux-arm64": "linux_arm64", "macos-arm64": "darwin_arm64",
                   "windows-amd64": "windows_amd64"}[target]
    base = [tools["odin"], "build", ".", "-o:speed", f"-target:{odin_target}"]

    def attempt(cmd, artifact):
        artifact.unlink(missing_ok=True)
        try:
            p = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, timeout=300)
            result = {"exit": p.returncode, "diagnostics": (p.stdout + p.stderr)[-3000:]}
            if p.returncode == 0 and artifact.is_file():
                result["artifact"] = subprocess.check_output(["file", "-b", artifact], text=True).strip()
                result["size_bytes"] = artifact.stat().st_size
            return result
        except subprocess.TimeoutExpired:
            return {"exit": None, "diagnostics": "300-second timeout"}

    direct = attempt([*base, f"-out:{path}"], path)
    if direct["exit"] == 0 and "executable" in direct.get("artifact", ""):
        return {**direct, "linker": "Odin default"}
    obj = path.with_suffix(".obj" if target == "windows-amd64" else ".o")
    generated = attempt([*base, "-build-mode:obj", f"-out:{obj}"], obj)
    result = {"exit": direct["exit"], "built": False, "direct_attempt": direct,
              "object_attempt": generated, "diagnostics": direct["diagnostics"]}
    # Use the same alternative cross C driver as Nim/Rust on Unix.
    # Windows Odin objects target the MSVC ABI; do not pretend MinGW is a supported SDK.
    if generated["exit"] == 0 and "artifact" in generated and target != "windows-amd64":
        link = [tools["zig"], "cc", "-target", zt, str(obj), "-o", str(path), "-lc", "-lm"]
        if target == "linux-arm64":
            link += ["-ldl", "-lpthread"]
        linked = attempt(link, path)
        result["zig_link_attempt"] = linked
        if linked["exit"] == 0 and "executable" in linked.get("artifact", ""):
            result.update(linked)
            result["built"] = True
            result["linker"] = "Odin object + Zig C cross-driver"
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in LANGUAGES:
        parser.add_argument("--" + name, default={"rust": "cargo", "d": "ldc2"}.get(name, name))
    parser.add_argument("--only", choices=LANGUAGES, help="update one language, retaining any existing results")
    parser.add_argument("--target", choices=TARGETS, help="update one target")
    parser.add_argument("--rust-windows-linker", help="optional MinGW-w64 compiler for Rust Windows GNU")
    parser.add_argument("--d-linux-lib-dir", type=Path, help="directory containing matching AArch64 Linux LDC static runtime libraries")
    parser.add_argument("--d-macos-lib-dir", type=Path, help="directory containing matching AArch64 macOS LDC static runtime libraries")
    parser.add_argument("--output", type=Path, default=ROOT / "poc/blood/portability.json")
    args = parser.parse_args()
    tools = {name: shutil.which(getattr(args, name)) for name in LANGUAGES}
    if not all(tools.values()):
        parser.error(f"tools not found: {tools}")
    results = json.loads(args.output.read_text()) if (args.only or args.target) and args.output.exists() else {}
    with tempfile.TemporaryDirectory(prefix="damas-cross-") as tmp:
        base = Path(tmp)
        env = os.environ.copy()
        env.setdefault("RUSTUP_HOME", str(Path.home() / ".rustup"))
        env.setdefault("CARGO_HOME", str(Path.home() / ".cargo"))
        env.update(GOCACHE=str(base / "go-cache"), GOPATH=str(base / "gopath"),
                   CGO_ENABLED="0", GOTOOLCHAIN="local", BLOOD_CPU="generic",
                   BLOOD_DB=str(base / "blood-db"), XDG_CACHE_HOME=str(base / "xdg"),
                   HOME=str(base / "home"), ZIG_GLOBAL_CACHE_DIR=str(base / "zig-cache"))
        Path(env["HOME"]).mkdir()
        for target, (zt, nos, gos, cpu, bt) in TARGETS.items():
            if args.target and args.target != target:
                continue
            results.setdefault(target, {})
            wrapper = base / "cross-cc"
            wrapper.write_text("#!/bin/sh\nexec " + shlex.quote(tools["zig"]) +
                               " cc -target " + shlex.quote(zt) + ' "$@"\n')
            wrapper.chmod(0o755)
            for lang in (args.only,) if args.only else LANGUAGES:
                path = base / (lang + ("-cross.exe" if gos == "windows" else "-cross"))
                path.unlink(missing_ok=True)
                cwd = ROOT
                child_env = env.copy()
                if lang == "zig":
                    cmd = [tools[lang], "build-exe", "-O", "ReleaseFast", "-fstrip",
                           "-target", zt, f"-femit-bin={path}", "src/core/nim_compare.zig"]
                    cmd += ["--cache-dir", str(base / "zig-local")]
                elif lang == "nim":
                    cmd = [tools[lang], "c", "-d:release", "--hints:off", f"--os:{nos}",
                           f"--cpu:{cpu}", "--cc:clang", f"--clang.exe:{wrapper}",
                           f"--clang.linkerexe:{wrapper}", f"--nimcache:{base / ('nim-' + target)}",
                           f"--out:{path}", "poc/nim/src/compare.nim"]
                elif lang == "go":
                    cwd = ROOT / "poc/go"
                    child_env.update(GOOS=gos, GOARCH=cpu)
                    cmd = [tools[lang], "build", "-buildvcs=false", "-trimpath", "-ldflags=-s -w", "-o",
                           str(path), "./cmd/compare"]
                elif lang == "rust":
                    cwd = ROOT / "poc/rust"
                    triple = "x86_64-pc-windows-gnu" if gos == "windows" else bt
                    target_dir = base / "rust"
                    child_env.update(CARGO_TARGET_DIR=str(target_dir))
                    linker = str(wrapper)
                    if gos == "windows" and args.rust_windows_linker:
                        linker = shutil.which(args.rust_windows_linker)
                        if not linker:
                            parser.error("Rust Windows linker not found")
                    child_env["CARGO_TARGET_" + triple.upper().replace("-", "_") + "_LINKER"] = linker
                    cmd = [tools[lang], "build", "--release", "--locked", "--offline", "--target", triple]
                elif lang == "odin":
                    print(target, lang, flush=True)
                    results[target][lang] = odin_cross(tools, path, target, zt, ROOT / "poc/odin", child_env)
                    args.output.write_text(json.dumps(results, indent=2) + "\n")
                    continue
                elif lang == "d":
                    cwd = ROOT / "poc/d"
                    cmd = [tools[lang], "-O3", "-release", "-boundscheck=on", f"-mtriple={bt}",
                           f"-of={path}", "rules.d", "search.d", "main.d"]
                    if gos != "windows":
                        libs = args.d_linux_lib_dir if gos == "linux" else args.d_macos_lib_dir
                        # LDC inserts its LLVM target spelling on Darwin; Zig
                        # expects its own spelling (aarch64-macos).
                        d_wrapper = base / "d-cross-cc"
                        d_wrapper.write_text("#!/usr/bin/env python3\n"
                            "import os, sys\n"
                            "args = iter(sys.argv[1:]); clean = []\n"
                            "for arg in args:\n"
                            "    if arg in ('-target', '--target'): next(args)\n"
                            "    elif not arg.startswith(('-target=', '--target=')): clean.append(arg)\n"
                            f"os.execv({tools['zig']!r}, [{tools['zig']!r}, 'cc', '-target', {zt!r}, *clean])\n")
                        d_wrapper.chmod(0o755)
                        cmd += [f"-gcc={d_wrapper}"]
                        if libs:
                            cmd += ["-defaultlib=", str(libs.resolve() / "libphobos2-ldc.a"),
                                    str(libs.resolve() / "libdruntime-ldc.a")]
                        if gos == "linux":
                            cmd += ["-L-lunwind"]
                else:
                    cwd = ROOT / "poc/blood"
                    cmd = [tools[lang], "build", "--release", "--opt=3", "--target", bt, "-o", str(path)]
                print(target, lang, flush=True)
                try:
                    p = subprocess.run(cmd, cwd=cwd, env=child_env, capture_output=True,
                                       text=True, timeout=300)
                    if p.returncode == 0 and lang == "rust":
                        built = target_dir / triple / "release" / ("damas-rust-poc.exe" if gos == "windows" else "damas-rust-poc")
                        if built.is_file():
                            shutil.copy2(built, path)
                    result = {"exit": p.returncode,
                              "diagnostics": (p.stdout + p.stderr)[-3000:]}
                    if p.returncode == 0 and path.is_file():
                        result["artifact"] = subprocess.check_output(["file", "-b", path], text=True).strip()
                        result["size_bytes"] = path.stat().st_size
                    else:
                        result["built"] = False
                except subprocess.TimeoutExpired:
                    result = {"built": False, "diagnostics": "300-second timeout"}
                if lang == "d":
                    result["linker"] = "LDC Windows add-on" if gos == "windows" else "LDC target runtime + Zig C cross-driver"
                    previous = results[target].get("d")
                    if previous and previous.get("exit") != 0:
                        result["previous_attempt"] = previous
                    # The LDC Darwin driver adds -lobjc even though this
                    # program has no Objective-C references. On a host without
                    # that SDK stub, try an ordinary strict link of its object
                    # with the real matching archives; no unresolved-symbol
                    # or fake-library workaround is allowed.
                    if gos == "darwin" and result.get("exit") != 0 and args.d_macos_lib_dir:
                        obj = path.with_suffix(".o")
                        obj.unlink(missing_ok=True)
                        build_obj = [tools[lang], "-c", "-O3", "-release", "-boundscheck=on",
                                     f"-mtriple={bt}", f"-of={obj}", "rules.d", "search.d", "main.d"]
                        libs = args.d_macos_lib_dir.resolve()
                        direct = result
                        generated = subprocess.run(build_obj, cwd=cwd, env=child_env,
                                                   capture_output=True, text=True, timeout=300)
                        result = {**direct, "ldc_driver_attempt": {k: v for k, v in direct.items() if k != "previous_attempt"},
                                  "object_attempt": {"exit": generated.returncode,
                                      "diagnostics": (generated.stdout + generated.stderr)[-3000:]}}
                        if generated.returncode == 0 and obj.is_file():
                            result["object_attempt"]["artifact"] = subprocess.check_output(["file", "-b", obj], text=True).strip()
                            path.unlink(missing_ok=True)
                            link = [tools["zig"], "cc", "-target", zt, str(obj),
                                    str(libs / "libphobos2-ldc.a"), str(libs / "libdruntime-ldc.a"),
                                    "-lc", "-lm", "-o", str(path)]
                            linked = subprocess.run(link, cwd=cwd, env=child_env,
                                                    capture_output=True, text=True, timeout=300)
                            result["zig_link_attempt"] = {"exit": linked.returncode,
                                "diagnostics": (linked.stdout + linked.stderr)[-3000:]}
                            if linked.returncode == 0 and path.is_file():
                                artifact = subprocess.check_output(["file", "-b", path], text=True).strip()
                                result.update(exit=0, built=True, artifact=artifact,
                                              size_bytes=path.stat().st_size,
                                              linker="LDC object + target runtime + Zig C cross-driver")
                if lang == "rust":
                    result["linker"] = "MinGW-w64" if gos == "windows" and args.rust_windows_linker else "Zig C cross-driver"
                    if gos == "windows" and args.rust_windows_linker and lang in results[target]:
                        previous = results[target][lang]
                        result["zig_attempt"] = previous.get("zig_attempt", previous)
                results[target][lang] = result
                args.output.write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    main()
