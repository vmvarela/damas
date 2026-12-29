#!/usr/bin/env python3
"""Four-language fixed-depth POC, Linux host (Python standard library only)."""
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
LANGUAGES = ("zig", "nim", "go", "blood")
ENTRY = {
    "zig": "src/core/nim_compare.zig",
    "nim": "poc/nim/src/compare.nim",
    "go": "poc/go/cmd/compare/main.go",
    "blood": "poc/blood/main.blood",
}
EDIT = {
    "zig": ('orelse "30"', 'orelse "31"'),
    "nim": ("else: 30", "else: 31"),
    "go": ("rounds := 30", "rounds := 31"),
    "blood": ("else { 30 }", "else { 31 }"),
}
FIXTURE = re.compile(r"^([^:\n]+):(\d+):(\d+):(\d+):(-?\d+):(\d+)$", re.M)


def run(command, cwd, env, allow_failure=False):
    """wait4 measures each process separately, unlike cumulative getrusage."""
    with tempfile.TemporaryFile() as output:
        start = time.perf_counter()
        proc = subprocess.Popen(command, cwd=cwd, env=env, stdout=output, stderr=output)
        _, status, usage = os.wait4(proc.pid, 0)
        proc.returncode = os.waitstatus_to_exitcode(status)
        elapsed = time.perf_counter() - start
        output.seek(0)
        text = output.read().decode(errors="replace")
    if proc.returncode and not allow_failure:
        raise RuntimeError(f"{command}: exit {proc.returncode}\n{text[-5000:]}")
    return {"seconds": elapsed, "peak_rss_kib": usage.ru_maxrss,
            "exit": proc.returncode, "output": text}


def config(language, checkout, cache, out, tools):
    env = os.environ.copy()
    cache.mkdir(parents=True, exist_ok=True)
    env.update(GOCACHE=str(cache / "go"), GOPATH=str(cache / "gopath"),
               GOAMD64="v1", CGO_ENABLED="0", GOTOOLCHAIN="local",
               BLOOD_DB=str(cache / "blood-db"), XDG_CACHE_HOME=str(cache / "xdg"),
               BLOOD_CPU="generic", HOME=str(cache / "home"))
    Path(env["HOME"]).mkdir(exist_ok=True)
    if language == "zig":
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
    return [tools[language], "build", "--release", "--opt=3", "-o", str(out)], checkout / "poc/blood", env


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
    parser.add_argument("--output", type=Path, default=ROOT / "poc/blood/results.json")
    parser.add_argument("--temp-dir", type=Path)
    for name in LANGUAGES:
        parser.add_argument("--" + name, default=name)
    args = parser.parse_args()
    if min(args.rounds, args.trials, args.build_trials) < 1:
        parser.error("positive rounds and trial counts required")
    tools = {name: shutil.which(getattr(args, name)) for name in LANGUAGES}
    if not all(tools.values()):
        parser.error(f"tools not found: {tools}")
    versions = {name: run([exe, "version" if name in ("zig", "go") else "--version"],
                          ROOT, os.environ)["output"].strip() for name, exe in tools.items()}
    cpu = Path("/proc/cpuinfo").read_text().split("model name", 1)[-1].splitlines()[0].split(":")[-1].strip()
    report = {"environment": {"platform": platform.platform(), "cpu": cpu,
                               "logical_cpus": os.cpu_count(),
                               "affinity": sorted(os.sched_getaffinity(0)),
                               "versions": versions},
              "rounds": args.rounds, "trials": args.trials,
              "build_trials": args.build_trials, "languages": {
                  name: {"clean": [], "incremental": [], "execute": []} for name in LANGUAGES}}

    def save():
        args.output.write_text(json.dumps(report, indent=2) + "\n")

    with tempfile.TemporaryDirectory(prefix="damas-four-", dir=args.temp_dir) as tmp:
        base = Path(tmp)
        checkout = base / "checkout"
        shutil.copytree(ROOT / "src/core", checkout / "src/core")
        for lang in ("nim", "go", "blood"):
            shutil.copytree(ROOT / f"poc/{lang}", checkout / f"poc/{lang}",
                            ignore=shutil.ignore_patterns(".blood", "__pycache__", "results.json"))
        subprocess.run(["git", "init", "-q", str(checkout)], check=True)
        bins = base / "bins"
        bins.mkdir()
        # Rotate order across rounds to mitigate host load and thermal drift.
        for trial in range(args.build_trials):
            for name in LANGUAGES[trial % 4:] + LANGUAGES[:trial % 4]:
                cache = base / "cache"
                out = bins / name
                cmd, cwd, env = config(name, checkout, cache, out, tools)
                print(f"clean {name} {trial+1}", flush=True)
                clean = run(cmd, cwd, env)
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
        report["golden_by_language"] = {name: golden(bins / name) for name in LANGUAGES}
        for name, cases in report["golden_by_language"].items():
            if cases != reference:
                raise RuntimeError(f"{name}: fixture mismatch (including nodes): {cases}")
        for name in LANGUAGES:
            run([str(bins / name), "--bench", "1"], ROOT, os.environ)
        expected_nodes = None
        for trial in range(args.trials):
            for name in LANGUAGES[trial % 4:] + LANGUAGES[:trial % 4]:
                print(f"execute {name} {trial+1}", flush=True)
                result = run([str(bins / name), "--bench", str(args.rounds)], ROOT, os.environ)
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
