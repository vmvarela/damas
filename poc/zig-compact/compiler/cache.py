#!/usr/bin/env python3
"""Compare explicit-output direct calls and fresh whole-cache compiler servers.

The latter is the compiler-level artifact cache used by the build system,
not a measurement of the full build.zig bootstrap/configuration/maker.
"""
import argparse
import json
from pathlib import Path
import shutil
import statistics
import struct
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
from study import output, update

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--trials", type=int, default=3)
parser.add_argument("--resume", action="store_true", help="resume on the same host only")
parser.add_argument("--modes", nargs="+", choices=("direct", "whole_cache"), default=("direct", "whole_cache"))
args = parser.parse_args()
assert args.trials > 0
assert subprocess.check_output(["zig", "version"], text=True).strip() == "0.17.1"
out = Path(__file__).with_name("cache_results.json")
results = {"direct": [], "whole_cache": []}
if args.resume and out.exists():
    previous = json.loads(out.read_text())["samples"]
    for k in results:
        results[k] = previous.get(k, [])

for trial in range(args.trials):
    for mode in tuple(args.modes)[::1 if trial % 2 == 0 else -1]:
        if len(results[mode]) > trial:
            continue
        with tempfile.TemporaryDirectory(prefix="zig-build-cache-") as tmp:
            work = Path(tmp)
            for name in ("rules.zig", "search.zig", "main.zig"):
                shutil.copy2(ROOT / name, work / name)
            source = work / "main.zig"
            local, global_cache = work / "local", work / "global"
            flags = ["--cache-dir", str(local), "--global-cache-dir", str(global_cache)]
            base = ["zig", "build-exe", "-O", "ReleaseFast", "-mcpu", "baseline", "-fstrip", *flags, str(source)]
            samples = {}
            for phase in ("cold", "unchanged", "edit", "unchanged_after_edit"):
                if phase == "edit":
                    source.write_text(source.read_text().replace('orelse "30"', 'orelse "31"'))
                begin = time.perf_counter()
                if mode == "direct":
                    binary = work / "study"
                    p = subprocess.run([*base, f"-femit-bin={binary}"], cwd=work, capture_output=True, text=True, timeout=300)
                    p.check_returncode()
                    sample = {"seconds": time.perf_counter() - begin, "status": 0}
                else:
                    with (work / "stderr.log").open("wb+") as err:
                        child = subprocess.Popen([*base, "-fno-incremental", "--listen=-", "--name", "study"],
                            cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err, bufsize=0)
                        try:
                            rec, binary = update(child, local, profile=False)
                            child.stdin.write(struct.pack("<II", 0, 0))
                            child.stdin.flush()
                            if child.wait(timeout=10) != 0:
                                raise RuntimeError("compiler server did not exit cleanly")
                        finally:
                            if child.poll() is None:
                                child.kill()
                                child.wait()
                        sample = {"seconds": time.perf_counter() - begin, "status": 0, "cache_hit": rec["cache_hit"]}
                samples[phase] = sample
                if mode == "whole_cache":
                    assert sample["cache_hit"] == phase.startswith("unchanged")
                assert output(binary, "--bench") == (
                    "BENCH:107190" if phase in ("cold", "unchanged") else "BENCH:110763")
                print(trial + 1, mode, phase, f'{sample["seconds"]:.3f}s', flush=True)
            results[mode].append(samples)
            out.write_text(json.dumps({"samples": results}, indent=2) + "\n")

summary = {}
for mode, trials in results.items():
    if not trials:
        continue
    summary[mode] = {}
    for phase in trials[0]:
        values = [trial[phase]["seconds"] for trial in trials]
        summary[mode][phase] = {"median": statistics.median(values), "min": min(values), "max": max(values)}
out.write_text(json.dumps({"samples": results, "summary": summary}, indent=2) + "\n")
