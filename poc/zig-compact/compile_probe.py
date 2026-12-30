#!/usr/bin/env python3
"""Measure a Zig CLI without engine code to expose build overhead."""
import json
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import time

SOURCE = """const std = @import("std");
pub fn main(init: std.process.Init) !void {
    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, std.heap.page_allocator);
    defer args.deinit();
    _ = args.next();
    const rounds = try std.fmt.parseUnsigned(usize, args.next() orelse "30", 10);
    std.debug.print("BENCH:{d}\\n", .{rounds});
}
"""

results = {"clean": [], "after_edit": [], "unchanged": []}
with tempfile.TemporaryDirectory(prefix="zig-compile-probe-") as tmp:
    root = Path(tmp)
    for i in range(3):
        work = root / str(i)
        work.mkdir()
        source = work / "main.zig"
        binary = work / "probe"
        source.write_text(SOURCE)
        cmd = ["zig", "build-exe", "-O", "ReleaseFast", "-mcpu", "baseline", "-fstrip",
               f"-femit-bin={binary}", "--cache-dir", str(work / "local"),
               "--global-cache-dir", str(work / "global"), str(source)]
        for phase in results:
            if phase == "after_edit":
                source.write_text(SOURCE.replace('orelse "30"', 'orelse "31"'))
            start = time.perf_counter()
            subprocess.run(cmd, check=True, capture_output=True, timeout=300)
            results[phase].append(time.perf_counter() - start)
        actual = subprocess.check_output([str(binary), "1"], stderr=subprocess.STDOUT, text=True)
        assert actual.strip() == "BENCH:1"
        shutil.rmtree(work)
report = {key: {"samples_seconds": vals, "median": statistics.median(vals),
                "min": min(vals), "max": max(vals)} for key, vals in results.items()}
Path(__file__).with_name("compile_probe.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report, indent=2))
