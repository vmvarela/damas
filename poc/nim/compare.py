#!/usr/bin/env python3
"""Compare semantic outcomes and timed fixed-depth searches on matched boards.

Usage: python3 poc/nim/compare.py ./zig-engine ./nim-engine
Both binaries print name:from:to:captures:score:nodes records.
The smoke is intentionally shallow, and nodes/s is *not* used as a CI gate.
"""
import subprocess
import sys
import time
from pathlib import Path


def run(binary: str):
    t0 = time.perf_counter()
    proc = subprocess.run([binary], text=True, capture_output=True, check=True)
    elapsed = time.perf_counter() - t0
    data = {}
    for raw in (proc.stdout + "\n" + proc.stderr).splitlines():
        bits = raw.strip().split(":")
        if len(bits) != 6:
            continue
        name, *numbers = bits
        try:
            values = tuple(int(v) for v in numbers)
        except ValueError:
            continue
        if name in data:
            raise RuntimeError(f"duplicate fixture: {name}")
        data[name] = values
    if not data:
        raise RuntimeError(f"no fixed-depth fixtures found in {binary}")
    return data, elapsed


def main():
    if len(sys.argv) != 3:
        raise SystemExit("usage: compare.py ZIG_EXEC NIM_EXEC")
    zig, zig_seconds = run(sys.argv[1])
    nim, nim_seconds = run(sys.argv[2])
    if set(zig) != set(nim):
        raise SystemExit(f"fixture mismatch: Zig={sorted(zig)} Nim={sorted(nim)}")

    failed = []
    print("position            Zig [from,to,caps,score]  Nim [from,to,caps,score]")
    for name in zig:
        a, b = zig[name][:4], nim[name][:4]
        verdict = "OK" if a == b else "DIFF"
        print(f"{name:20} {str(a):25} {str(b):25} {verdict}")
        if a != b:
            failed.append(name)

    zig_nodes = sum(x[4] for x in zig.values())
    nim_nodes = sum(x[4] for x in nim.values())
    print(f"Zig: {zig_seconds:.3f}s, {zig_nodes} nodes, "
          f"{zig_nodes / zig_seconds:,.0f} nodes/s (process startup included)")
    print(f"Nim: {nim_seconds:.3f}s, {nim_nodes} nodes, "
          f"{nim_nodes / nim_seconds:,.0f} nodes/s (process startup included)")
    print("Note: this is a smoke-level timing, not a statistically meaningful "
          "benchmark. Use repeated searches and exclude process startup "
          "before interpreting speed.")
    if failed:
        raise SystemExit("Semantic differences in: " + ", ".join(failed))


if __name__ == "__main__":
    main()
