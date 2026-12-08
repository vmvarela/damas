#!/usr/bin/env python3
"""Compare Zig, Nim and Go: golden positions, warmed repeatable workloads.

Use the same runner, build optimizations and search depths. Report medians of
multiple in-process repetitions, not a single startup-dominated invocation.
The program treats mismatched moves/scores as failures; timing is diagnostic.
"""
from __future__ import annotations

import argparse
import gzip
import json
import platform
import re
import statistics
import subprocess
import time
from pathlib import Path

FIXTURE = re.compile(r"^([^:\n]+):([0-9]+):([0-9]+):([0-9]+):(-?[0-9]+):([0-9]+)$", re.M)
BENCH = re.compile(r"^BENCH:([0-9]+)$", re.M)
INNER = re.compile(r"^INNER_MS:([0-9.]+)$", re.M)


def run(argv: list[str], timeout: int = 180) -> tuple[str, float]:
    start = time.perf_counter()
    proc = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
    seconds = time.perf_counter() - start
    if proc.returncode:
        raise RuntimeError(f"{' '.join(argv)} exited {proc.returncode}:\n"
                           f"stdout:\n{proc.stdout[-3000:]}\nstderr:\n{proc.stderr[-3000:]}")
    return proc.stdout + "\n" + proc.stderr, seconds


def golden(command: list[str]) -> dict[str, tuple[int, ...]]:
    stdout, _ = run(command)
    cases = {}
    for match in FIXTURE.finditer(stdout):
        name = match.group(1)
        if name in cases:
            raise RuntimeError(f"duplicate fixture: {name}")
        cases[name] = tuple(map(int, match.groups()[1:]))
    if len(cases) != 7:
        raise RuntimeError(f"expected seven golden fixtures, got: {sorted(cases)}")
    return cases


def benchmark(command: list[str], rounds: int, trials: int) -> dict:
    run(command + ["--bench", "1"])  # separate warmup process
    data = []
    for _ in range(trials):
        output, seconds = run(command + ["--bench", str(rounds)])
        matches = BENCH.findall(output)
        if len(matches) != 1:
            raise RuntimeError(f"expected one BENCH:nodes line: {output[-600:]}")
        nodes = int(matches[0])
        if nodes <= 0:
            raise RuntimeError("benchmark must explore positive number of nodes")
        inner = INNER.findall(output)
        inner_seconds = float(inner[0]) / 1000 if len(inner) == 1 else None
        data.append({"seconds": seconds, "nodes": nodes,
                     "nodes_per_second": nodes / seconds,
                     "engine_seconds": inner_seconds,
                     "engine_nodes_per_second": nodes / inner_seconds
                         if inner_seconds is not None and inner_seconds > 0 else None})
    engine_rates = [x["engine_nodes_per_second"] for x in data
                    if x["engine_nodes_per_second"] is not None]
    return {
        "rounds": rounds,
        "trials": trials,
        "nodes": data[0]["nodes"],
        "median_seconds": statistics.median(x["seconds"] for x in data),
        "median_nodes_per_second": statistics.median(x["nodes_per_second"] for x in data),
        "median_engine_nodes_per_second": statistics.median(engine_rates) if engine_rates else None,
        "measurements": data,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zig", required=True, type=Path)
    parser.add_argument("--zig-wasm", type=Path)
    parser.add_argument("--zig-wasm-runner", type=Path)
    parser.add_argument("--zig-production-wasm", type=Path)
    parser.add_argument("--nim", required=True, type=Path)
    parser.add_argument("--go", required=True, type=Path)
    parser.add_argument("--nim-js", type=Path)
    parser.add_argument("--nim-js-bench", type=Path)
    parser.add_argument("--go-wasm", type=Path)
    parser.add_argument("--wasm-runner", type=Path)
    parser.add_argument("--rounds", type=int, default=30)
    parser.add_argument("--trials", type=int, default=5)
    parser.add_argument("--browser-rounds", type=int, default=6)
    parser.add_argument("--output", type=Path)
    a = parser.parse_args()
    if not (1 <= a.rounds <= 1000 and 1 <= a.trials <= 10):
        parser.error("invalid rounds/trials")

    cmds = {
        "zig": [str(a.zig.resolve())],
        "nim": [str(a.nim.resolve())],
        "go": [str(a.go.resolve())],
    }
    if a.zig_wasm:
        if not a.zig_wasm_runner:
            parser.error("--zig-wasm requires --zig-wasm-runner")
        cmds["zig_wasm"] = ["node", str(a.zig_wasm_runner.resolve()),
                            str(a.zig_wasm.resolve())]
    if a.nim_js:
        cmds["nim_js"] = ["node", str(a.nim_js.resolve())]
    if a.go_wasm:
        if not a.wasm_runner:
            parser.error("--go-wasm requires --wasm-runner")
        cmds["go_wasm"] = ["node", str(a.wasm_runner.resolve()),
                           str(a.go_wasm.resolve())]

    baseline = golden(cmds["zig"])
    print("\nGolden positions (origin, destination, captures, evaluation, nodes)")
    for language, command in cmds.items():
        cases = golden(command)
        if cases.keys() != baseline.keys():
            raise SystemExit(f"{language}: different fixture names {sorted(cases)}")
        bad = []
        for name, zig_values in baseline.items():
            current = cases[name]
            same = current[:4] == zig_values[:4]  # move, captures, score
            if not same:
                bad.append((name, zig_values, current))
            print(f"  {language:8s} {name:20s}: {current}"
                  f"{'  DIFF!' if not same else ''}")
        if bad:
            raise SystemExit(f"{language} disagrees with Zig: {bad}")
    print("PARITY OK: all seven positions match across all selected runtimes")

    results = {"environment": {"os": platform.platform(),
                               "cpu_count": __import__("os").cpu_count()},
               "golden": {k: list(v) for k, v in baseline.items()},
               "benchmarks": {}}
    print("\nNative fixed-depth workload (median; process startup is amortized)")
    for language in ("zig", "nim", "go"):
        res = benchmark(cmds[language], a.rounds, a.trials)
        results["benchmarks"][language] = res
        print(f"  {language:8s}: {res['median_nodes_per_second']:,.0f} nodes/s; "
              f"{res['nodes']:,} nodes in {res['median_seconds']:.4f}s")
    zig_rate = results["benchmarks"]["zig"]["median_nodes_per_second"]
    for language in ("nim", "go"):
        rate = results["benchmarks"][language]["median_nodes_per_second"]
        print(f"  {language}/zig speed ratio: {rate/zig_rate:.2f}x")

    if "zig_wasm" in cmds and "nim_js" in cmds and "go_wasm" in cmds:
        print("\nBrowser-oriented runtimes under Node (NOT native comparisons)")
        for language in ("zig_wasm", "nim_js", "go_wasm"):
            # The Nim JS backend has no std/os command-line argument support.
            # Use a separate benchmark entrypoint with a fixed repeat count.
            if language == "nim_js":
                if not a.nim_js_bench:
                    parser.error("--nim-js requires --nim-js-bench for browser benchmarks")
                command = ["node", str(a.nim_js_bench.resolve())]
            else:
                command = cmds[language]
            res = benchmark(command, a.browser_rounds,
                            min(a.trials, 3))
            results["benchmarks"][language] = res
            inner = res["median_engine_nodes_per_second"]
            hot = f"engine-only {inner:,.0f} nodes/s" if inner else "engine-only unavailable"
            print(f"  {language:8s}: wall {res['median_nodes_per_second']:,.0f} nodes/s; "
                  f"{hot}; {res['nodes']:,} nodes in {res['median_seconds']:.4f}s")

    # Engine-only artifact comparison, plus a separate fully featured
    # production Zig WASM size (protocol/server game state not present in the
    # benchmark-only artifacts). Go's wasm_exec.js is also separately counted.
    candidates = {
        "zig_engine_wasm": a.zig_wasm,
        "zig_production_wasm": a.zig_production_wasm,
        "nim_engine_js": a.nim_js,
        "go_engine_wasm": a.go_wasm,
    }
    results["artifact_sizes_bytes"] = {}
    for name, path in candidates.items():
        if not path:
            continue
        content = path.read_bytes()
        size = {"raw": len(content),
                "gzip": len(gzip.compress(content, compresslevel=9))}
        results["artifact_sizes_bytes"][name] = size
        print(f"  {name:21}: raw={size['raw']:,}B gzip={size['gzip']:,}B")

    if a.output:
        a.output.parent.mkdir(parents=True, exist_ok=True)
        a.output.write_text(json.dumps(results, indent=2) + "\n")
        print(f"saved results to {a.output}")


if __name__ == "__main__":
    main()
