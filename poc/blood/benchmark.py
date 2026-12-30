#!/usr/bin/env python3
"""Seven-language fixed-depth POC, Linux host (Python standard library only)."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import shutil
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
LANGUAGES = ("zig", "nim", "go", "blood", "rust", "odin", "d")
CANDIDATES = (*LANGUAGES, "compact")
ENTRY = {
    "zig": "src/core/nim_compare.zig",
    "nim": "poc/nim/src/compare.nim",
    "go": "poc/go/cmd/compare/main.go",
    "blood": "poc/blood/main.blood",
    "rust": "poc/rust/src/main.rs",
    "odin": "poc/odin/main.odin",
    "d": "poc/d/main.d",
    "compact": "poc/zig-compact/main.zig",
}
EDIT = {
    "zig": ('orelse "30"', 'orelse "31"'),
    "nim": ("else: 30", "else: 31"),
    "go": ("rounds := 30", "rounds := 31"),
    "blood": ("else { 30 }", "else { 31 }"),
    "rust": ("None => 30,", "None => 31,"),
    "odin": ("rounds := 30", "rounds := 31"),
    "d": ("rounds = 30", "rounds = 31"),
    "compact": ('orelse "30"', 'orelse "31"'),
}
FIXTURE = re.compile(r"^([^:\n]+):(\d+):(\d+):(\d+):(-?\d+):(\d+)$", re.M)


def run(command, cwd, env, time_tool=None):
    """GNU time measures the executable's own RSS, not its Python parent."""
    with tempfile.NamedTemporaryFile() as rss:
        if time_tool:
            command = [time_tool, "-f", "%M", "-o", rss.name, "--", *command]
        start = time.perf_counter()
        proc = subprocess.run(command, cwd=cwd, env=env, capture_output=True, text=True, timeout=300)
        result = {"seconds": time.perf_counter() - start, "exit": proc.returncode,
                  "output": proc.stdout + proc.stderr}
        if proc.returncode:
            raise RuntimeError(f"{command}: exit {proc.returncode}\n{result['output'][-5000:]}")
        if time_tool:
            result["peak_rss_kib"] = int(Path(rss.name).read_text().strip())
        return result


def config(language, checkout, cache, out, tools):
    env = os.environ.copy()
    env.setdefault("RUSTUP_HOME", str(Path.home() / ".rustup"))
    env.setdefault("CARGO_HOME", str(Path.home() / ".cargo"))
    cache.mkdir(parents=True, exist_ok=True)
    env.update(GOCACHE=str(cache / "go"), GOPATH=str(cache / "gopath"),
               GOAMD64="v1", CGO_ENABLED="0", GOTOOLCHAIN="local",
               BLOOD_DB=str(cache / "blood-db"), XDG_CACHE_HOME=str(cache / "xdg"),
               BLOOD_CPU="generic", HOME=str(cache / "home"))
    Path(env["HOME"]).mkdir(exist_ok=True)
    if language in ("zig", "compact"):
        command = [tools[language], "build-exe", "-O", "ReleaseFast", "-mcpu", "baseline",
                   "-fstrip", f"-femit-bin={out}", "--cache-dir", str(cache / "zig-local"),
                   "--global-cache-dir", str(cache / "zig-global"), ENTRY[language]]
        return command, checkout, env
    if language == "nim":
        command = [tools[language], "c", "-d:release", "--hints:off", "--passL:-s",
                   f"--nimcache:{cache / 'nim'}", f"--out:{out}", ENTRY[language]]
        return command, checkout, env
    if language == "go":
        command = [tools[language], "build", "-buildvcs=false", "-trimpath", "-ldflags=-s -w", "-o", str(out), "./cmd/compare"]
        return command, checkout / "poc/go", env
    if language == "rust":
        env.update(CARGO_TARGET_DIR=str(cache / "rust"), RUSTFLAGS="-C target-cpu=x86-64")
        return [tools[language], "build", "--release", "--locked", "--offline"], checkout / "poc/rust", env
    if language == "odin":
        return [tools[language], "build", ".", "-o:speed", "-microarch:x86-64",
                "-extra-linker-flags:-s", f"-out:{out}"], checkout / "poc/odin", env
    if language == "d":
        return [tools[language], "-O3", "-release", "-boundscheck=on", "-mcpu=x86-64",
                "-L=-s", f"-of={out}", "rules.d", "search.d", "main.d"], checkout / "poc/d", env
    return [tools[language], "build", "--release", "--opt=3", "-o", str(out)], checkout / "poc/blood", env


def materialize(language, cache, out):
    if language == "rust":
        shutil.copy2(cache / "rust/release/damas-rust-poc", out)


def summarize(samples, key):
    values = [sample[key] for sample in samples]
    return {"median": statistics.median(values), "min": min(values), "max": max(values),
            "mad": statistics.median(abs(x - statistics.median(values)) for x in values)}


def golden(binpath):
    r = run([str(binpath)], ROOT, os.environ)
    cases = {m[0]: list(map(int, m[1:])) for m in FIXTURE.findall(r["output"])}
    if len(cases) != 7:
        raise RuntimeError(f"expected seven distinct fixtures: {r['output']}")
    return cases


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=30)
    parser.add_argument("--trials", type=int, default=9)
    parser.add_argument("--build-trials", type=int, default=3)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--temp-dir", type=Path)
    parser.add_argument("--time", default="time", help="GNU time executable")
    parser.add_argument("--reuse-build-report", type=Path, help="repeat execution only; keep completed compilation samples")
    parser.add_argument("--languages", choices=CANDIDATES, nargs="+", default=LANGUAGES,
                        help="subset including reference zig; use a separate --output for comparisons")
    for name in LANGUAGES:
        parser.add_argument("--" + name, default={"rust": "cargo", "d": "ldc2"}.get(name, name))
    args = parser.parse_args()
    if min(args.rounds, args.trials, args.build_trials) < 1:
        parser.error("positive rounds and trial counts required")
    languages = tuple(args.languages)
    if "zig" not in languages or len(set(languages)) != len(languages):
        parser.error("select unique languages including the reference zig")
    if args.output is None:
        if languages != LANGUAGES:
            parser.error("--output is required for a subset to preserve the seven-language report")
        args.output = ROOT / "poc/blood/results.json"
    tools = {name: shutil.which(args.zig if name == "compact" else getattr(args, name)) for name in languages}
    if not all(tools.values()):
        parser.error(f"tools not found: {tools}")
    time_tool = shutil.which(args.time)
    if not time_tool:
        parser.error("GNU time is required for executable-only peak RSS")
    versions = {name: run([exe, "version" if name in ("zig", "go", "odin", "compact") else "--version"],
                          ROOT, os.environ)["output"].strip() for name, exe in tools.items()}
    if "d" in versions:
        versions["d"] = versions["d"].split("\n\n", 1)[0]
    if "rust" in versions:
        versions["rust"] += "; " + run([str(Path(tools["rust"]).with_name("rustc")), "--version"], ROOT, os.environ)["output"].strip()
    cpu = Path("/proc/cpuinfo").read_text().split("model name", 1)[-1].splitlines()[0].split(":")[-1].strip()
    report = {"environment": {"platform": platform.platform(), "cpu": cpu,
                               "logical_cpus": os.cpu_count(),
                               "affinity": sorted(os.sched_getaffinity(0)),
                               "versions": versions},
              "rounds": args.rounds, "trials": args.trials,
              "build_trials": args.build_trials, "languages": {
                  name: {"clean": [], "incremental": [], "execute": []} for name in languages}}

    if args.reuse_build_report:
        previous = json.loads(args.reuse_build_report.read_text())
        for key in ("environment", "rounds", "trials", "build_trials"):
            if previous[key] != report[key]:
                parser.error(f"build report mismatch: {key}")
        report = previous
        for name in languages:
            result = report["languages"][name]
            if any(len(result[phase]) != args.build_trials for phase in ("clean", "incremental")):
                parser.error("build report incomplete")
            result["execute"] = []
            result.pop("execution_summary", None)
            for phase in ("clean", "incremental"):
                for sample in result[phase]:
                    sample.pop("peak_rss_kib", None)
    report["execution_memory_method"] = "GNU time maximum resident set size (KiB)"
    def save():
        args.output.write_text(json.dumps(report, indent=2) + "\n")

    with tempfile.TemporaryDirectory(prefix="damas-bench-", dir=args.temp_dir) as tmp:
        base = Path(tmp)
        checkout = base / "checkout"
        shutil.copytree(ROOT / "src/core", checkout / "src/core")
        for lang in languages:
            if lang == "zig":
                continue
            directory = "zig-compact" if lang == "compact" else lang
            shutil.copytree(ROOT / f"poc/{directory}", checkout / f"poc/{directory}",
                            ignore=shutil.ignore_patterns(".blood", "__pycache__", "results.json", "target"))
        subprocess.run(["git", "init", "-q", str(checkout)], check=True)
        bins = base / "bins"
        bins.mkdir()
        # Rotate order across rounds to mitigate host load and thermal drift.
        if args.reuse_build_report:
            for name in languages:
                cache = base / "cache"
                out = bins / name
                cmd, cwd, env = config(name, checkout, cache, out, tools)
                print(f"rebuild {name} for execution", flush=True)
                run(cmd, cwd, env)
                materialize(name, cache, out)
                if out.stat().st_size != report["languages"][name]["size_bytes"]:
                    raise RuntimeError(f"{name}: rebuilt artifact size differs")
                shutil.rmtree(cache)
        for trial in range(0 if args.reuse_build_report else args.build_trials):
            for name in languages[trial % len(languages):] + languages[:trial % len(languages)]:
                cache = base / "cache"
                out = bins / name
                cmd, cwd, env = config(name, checkout, cache, out, tools)
                print(f"clean {name} {trial+1}", flush=True)
                clean = run(cmd, cwd, env)
                materialize(name, cache, out)
                report["languages"][name]["clean"].append(clean)
                pristine = out.with_suffix(".pristine")
                shutil.copy2(out, pristine)
                path = checkout / ENTRY[name]
                original = path.read_text()
                old, new = EDIT[name]
                assert original.count(old) == 1, (name, old)
                # Change one real constant in the CLI in the temporary copy;
                # no tracked source in the checkout used by the user is edited.
                try:
                    path.write_text(original.replace(old, new))
                    print(f"incremental {name} {trial+1}", flush=True)
                    incremental = run(cmd, cwd, env)
                    report["languages"][name]["incremental"].append(incremental)
                finally:
                    path.write_text(original)
                # Benchmark the pristine release, not the temporary edit.
                os.replace(pristine, out)
                shutil.rmtree(cache)
                report["languages"][name]["size_bytes"] = out.stat().st_size
                report["languages"][name]["build_summary"] = {
                    phase: summarize(report["languages"][name][phase], "seconds")
                    for phase in ("clean", "incremental")}
                save()
        reference = golden(bins / "zig")
        report["golden"] = reference
        report["golden_by_language"] = {name: golden(bins / name) for name in languages}
        for name, cases in report["golden_by_language"].items():
            if cases != reference:
                raise RuntimeError(f"{name}: fixture mismatch (including nodes): {cases}")
        for name in languages:
            run([str(bins / name), "--bench", "1"], ROOT, os.environ)
        expected_nodes = None
        for trial in range(args.trials):
            for name in languages[trial % len(languages):] + languages[:trial % len(languages)]:
                print(f"execute {name} {trial+1}", flush=True)
                result = run([str(bins / name), "--bench", str(args.rounds)], ROOT, os.environ, time_tool)
                m = re.search(r"^BENCH:(\d+)$", result["output"], re.M)
                if not m:
                    raise RuntimeError(result["output"])
                result["nodes"] = int(m[1])
                expected_nodes = expected_nodes or result["nodes"]
                if result["nodes"] != expected_nodes:
                    raise RuntimeError(f"{name}: different node count")
                report["languages"][name]["execute"].append(result)
                report["languages"][name]["execution_summary"] = {
                    key: summarize(report["languages"][name]["execute"], key)
                    for key in ("seconds", "peak_rss_kib")}
                save()
    print(f"All fixture and benchmark checks passed. Saved {args.output}")


if __name__ == "__main__":
    main()
