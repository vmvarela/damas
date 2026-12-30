#!/usr/bin/env python3
"""Profile Zig 0.17.1 via its compiler-server protocol (Linux x86_64)."""
import argparse
import collections
import json
import os
from pathlib import Path
import platform
import select
import shutil
import statistics
import struct
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
GOLDEN = """opening-english:10:13:0:31:134
opening-spanish:10:13:0:31:134
forced-capture:9:27:2:99999:1
flying-king:18:31:1:99997:13
promotion:27:30:0:99999:2
stalemate:8:17:1:0:1
draw-clock:18:21:0:0:0"""
PROBE = """const std = @import("std");
pub fn main(init: std.process.Init) !void {
    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, std.heap.page_allocator);
    defer args.deinit();
    _ = args.next();
    const rounds = try std.fmt.parseUnsigned(usize, args.next() orelse "30", 10);
    std.debug.print("BENCH:{d}\\n", .{rounds});
}
"""
# Same source and flags within backend comparisons. Minimal changes only Init.
CASES = {
    "engine-release-llvm": ("engine", "ReleaseFast", "-fllvm", False),
    "engine-release-native": ("engine", "ReleaseFast", "-fno-llvm", False),
    "engine-debug-llvm": ("engine", "Debug", "-fllvm", False),
    "engine-debug-native": ("engine", "Debug", "-fno-llvm", False),
    "engine-release-minimal": ("engine", "ReleaseFast", "-fllvm", True),
    "probe-release-full": ("probe", "ReleaseFast", "-fllvm", False),
    "probe-release-minimal": ("probe", "ReleaseFast", "-fllvm", True),
}
# Stats and wire header defined in the pinned compiler's lib/std/{zig/Server,Build/abi}.zig.
STATS = ("reachable_files", "imported_files", "generic_instances", "inline_calls",
         "cpu_parse_ns", "cpu_astgen_ns", "cpu_sema_ns", "cpu_codegen_ns", "cpu_link_ns",
         "wall_files_ns", "wall_decls_ns", "wall_llvm_emit_ns", "wall_link_flush_ns")


def parse_report(data):
    header = struct.Struct("<4I9Q4I")
    values = header.unpack_from(data)
    pass_len, nfiles, ndecls, flags = values[-4:]
    report = dict(zip(STATS, values[:-4]))
    report.update(use_llvm=bool(flags & 1), reported_declarations=ndecls)
    offset = header.size + pass_len

    def string():
        nonlocal offset
        end = data.index(0, offset)
        text = data[offset:end].decode("utf-8", "replace")
        offset = end + 1
        return text

    files = [string() for _ in range(nfiles)]
    per_file = collections.defaultdict(int)
    declarations = []
    for _ in range(ndecls):
        name = string()
        file_index, sema_count, sema, codegen, link = struct.unpack_from("<2I3Q", data, offset)
        offset += 32
        file = files[file_index]
        if "/lib/std/" in file:
            file = "std/" + file.split("/lib/std/", 1)[1]
        elif "/lib/compiler_rt/" in file:
            file = "compiler_rt/" + file.split("/lib/compiler_rt/", 1)[1]
        per_file[file] += sema
        declarations.append({"file": file, "declaration": name, "sema_count": sema_count, "sema_ns": sema,
                             "codegen_ns": codegen, "link_ns": link})
    if offset != len(data):
        raise ValueError(f"time-report format mismatch: {offset} of {len(data)}")
    report["top_sema_files"] = [{"file": k, "sema_ns": v}
                                for k, v in sorted(per_file.items(), key=lambda x: -x[1])[:8]]
    report["top_sema_declarations"] = sorted(declarations, key=lambda x: -x["sema_ns"])[:5]
    return report


def receive(fd, n, deadline):
    out = bytearray()
    while len(out) < n:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            raise TimeoutError("compiler server update timed out")
        chunk = os.read(fd, n - len(out))
        if not chunk:
            raise EOFError("compiler server closed stdout")
        out += chunk
    return bytes(out)


def update(child, local, profile=True):
    start = time.perf_counter()
    child.stdin.write(struct.pack("<II", 1, 0))  # Client.Message.update
    child.stdin.flush()
    deadline = time.monotonic() + 180
    report, artifact, cache_hit = None, None, False
    while True:
        tag, size = struct.unpack("<II", receive(child.stdout.fileno(), 8, deadline))
        body = receive(child.stdout.fileno(), size, deadline)
        if tag == 0 and body != b"0.17.1":
            raise ValueError(f"unexpected compiler version {body!r}")
        if tag == 11:
            report = parse_report(body)
        elif tag == 2:
            cache_hit = bool(body[0] & 1)
            artifact = local / "o" / body[1:].hex() / "study"
        elif tag == 1:  # ErrorBundle terminates an update, including success.
            extra, strings = struct.unpack_from("<II", body)
            if extra or strings:
                raise RuntimeError(f"compiler error bundle: {body[8+4*extra:].decode('utf-8', 'replace')}")
            break
    seconds = time.perf_counter() - start
    if profile and report is None:
        raise RuntimeError("no compiler time report")
    if artifact is None or not artifact.is_file():
        raise RuntimeError(f"missing executable {artifact}")
    return {"seconds": seconds, "stats": report, "size_bytes": artifact.stat().st_size, "cache_hit": cache_hit}, artifact


def output(binary, *args):
    return subprocess.check_output([str(binary), *args], stderr=subprocess.STDOUT, text=True, timeout=120).strip()


def session(zig, work, case, comments=False):
    kind, optimize, backend, minimal = CASES[case]
    if kind == "engine":
        for name in ("rules.zig", "search.zig", "main.zig"):
            shutil.copy2(ROOT / name, work / name)
        source = (work / "main.zig").read_text()
    else:
        source = PROBE
    if minimal:
        source = source.replace("std.process.Init)", "std.process.Init.Minimal)").replace("init.minimal.args", "init.args")
    main = work / "main.zig"
    main.write_text(source)
    local, global_cache = work / "local", work / "global"
    cmd = [zig, "build-exe", "-O", optimize, "-mcpu", "baseline", backend,
           "-fincremental", "--listen=-", "--time-report", "--name", "study",
           "--cache-dir", str(local), "--global-cache-dir", str(global_cache), str(main)]
    if optimize == "ReleaseFast":
        cmd.insert(2, "-fstrip")
    result = {"command": ["zig", *[x.replace(str(work), "<work>") for x in cmd[1:]]], "phases": {}}
    with (work / "stderr.log").open("wb+") as err:
        child = subprocess.Popen(cmd, cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 stderr=err, bufsize=0)
        try:
            phases = ("cold", "edit", "comment", "unchanged") if comments else ("cold", "edit", "unchanged")
            for phase in phases:
                if phase == "edit":
                    main.write_text(source.replace('orelse "30"', 'orelse "31"'))
                elif phase == "comment":
                    main.write_text(main.read_text() + "\n// comment-only update\n")
                rec, artifact = update(child, local)
                result["phases"][phase] = rec
                if kind == "engine":
                    assert output(artifact) == GOLDEN
                    # Default iteration count must change; no silent stale executable.
                    rounds = 30 if phase == "cold" else 31
                    assert output(artifact, "--bench") == f"BENCH:{3573*rounds}"
                else:
                    assert output(artifact) == f"BENCH:{30 if phase == 'cold' else 31}"
                print(case, phase, f'{rec["seconds"]:.3f}s', flush=True)
            if kind == "engine":
                timings = []
                for _ in range(3):
                    begin = time.perf_counter()
                    assert output(artifact, "--bench", "30") == "BENCH:107190"
                    timings.append(time.perf_counter() - begin)
                result["runtime_seconds"] = timings
            child.stdin.write(struct.pack("<II", 0, 0))
            child.stdin.flush()
            if child.wait(timeout=10) != 0:
                raise RuntimeError("compiler server did not exit cleanly")
        except Exception as e:
            result["error"] = str(e)
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()
            err.seek(0)
            result["stderr"] = err.read().decode("utf-8", "replace")
    return result


def summarize(results):
    summaries = {}
    for case, trials in results.items():
        valid = [trial for trial in trials if "error" not in trial]
        if not valid:
            continue
        def stats(values):
            return {"median": statistics.median(values), "min": min(values), "max": max(values)}
        summary = {}
        for phase in valid[0]["phases"]:
            summary[phase] = stats([t["phases"][phase]["seconds"] for t in valid])
            summary[phase]["phase_medians_ns"] = {
                k: statistics.median(t["phases"][phase]["stats"][k] for t in valid)
                for k in STATS if k.endswith("_ns")
            }
        runtime = [v for trial in valid for v in trial.get("runtime_seconds", [])]
        if runtime:
            summary["runtime"] = stats(runtime)
        summary["size_bytes"] = valid[0]["phases"]["cold"]["size_bytes"]
        summary["successful_trials"] = len(valid)
        summaries[case] = summary
    return summaries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zig", default="zig")
    parser.add_argument("--trials", type=int, default=3)
    parser.add_argument("--comments", action="store_true", help="also test a comment-only source change")
    parser.add_argument("--cases", nargs="+", choices=CASES, default=list(CASES))
    parser.add_argument("--output", type=Path, default=Path(__file__).with_name("results.json"))
    args = parser.parse_args()
    zig = shutil.which(args.zig)
    if not zig or subprocess.check_output([zig, "version"], text=True).strip() != "0.17.1":
        parser.error("this protocol study requires Zig 0.17.1")
    if args.trials < 1:
        parser.error("positive trials required")
    cpu = Path("/proc/cpuinfo").read_text().split("model name", 1)[-1].splitlines()[0].split(":")[-1].strip()
    report = {"environment": {"platform": platform.platform(), "cpu": cpu,
                               "logical_cpus": os.cpu_count(), "zig": "0.17.1"},
              "trials": args.trials, "cases": {case: [] for case in args.cases}}
    for trial in range(args.trials):
        n = trial % len(args.cases)
        for case in args.cases[n:] + args.cases[:n]:
            with tempfile.TemporaryDirectory(prefix="zig-profile-") as tmp:
                result = session(zig, Path(tmp), case, args.comments)
                report["cases"][case].append(result)
                if "error" in result:
                    print(case, result["error"], result["stderr"], flush=True)
                report["summary"] = summarize(report["cases"])
                args.output.write_text(json.dumps(report, separators=(",", ":")) + "\n")
    if any("error" in t for trials in report["cases"].values() for t in trials):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
