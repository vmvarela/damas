# Zig 0.17.1 compiler study

An isolated follow-up to the compact fixed-depth [Damas POC](../README.md).
No compiler source, engine source, historical benchmarks or production
configuration are modified. The goal is to identify where time goes, and
whether existing incremental compilation gives a practical improvement.

## Method

One Linux x86-64 cloud host, Intel Xeon Platinum 8370C, nine logical CPUs.
Official Zig 0.17.1 archive SHA-256
`3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a`
verified from [official index](https://ziglang.org/download/index.json).
Python 3 standard library only. Reproduce from this directory:

```sh
python3 study.py
python3 cache.py --modes direct --trials 1
python3 cache.py --resume --modes whole_cache --trials 2
python3 study.py --trials 1 --cases probe-release-minimal --comments --output comment_results.json
```

The pinned compiler's `--listen=- --time-report -fincremental` protocol exposes
its measured phase times and per-declaration records. This is the compiler
server used underneath the build system's watch functionality, not a timed
editor task or entire build graph. The Python harness issues real update
messages, waits for the compiler's terminating error-bundle record, and
checks the executable returned by its cache digest. Each of seven cases has
three independent cold cache / server sessions in rotated order, with a
real change to the default iteration count (30 -> 31), then an unchanged
update (63 instrumented compiler updates in total). Every engine update
runs the seven golden fixtures and verifies default workload changed to
110,763 nodes after the edit, rather than silently using a stale binary.
After the final update of each engine session, three executions explicitly
run 30 rounds (107,190 nodes) to measure runtime (45 samples). Native
backend is forced with `-fno-llvm`, LLVM with `-fllvm`. Both release variants
use ReleaseFast, baseline CPU and strip; Debug variants are unstripped.
Only the Init.Minimal variant changes the CLI entrypoint (same outputs).
The tiny CLI contains the same argument parsing and debug printing, but
no engine. Debug and release differ in safety and optimization. Independently of the seven fixture/benchmark checks in the profiled outputs, Zig 0.17.1 with the forced native Debug backend passed all six existing compact differential test blocks against the unmodified original engine (1,031 move-list/board cases, generated searches, repetition, hash and edge checks). Reproduce with the same temporary reference copy as [verify.py](../verify.py), using `zig test -ODebug -fno-llvm --dep reference -Mroot=poc/zig-compact/tests.zig -Mreference=<temporary-reference>/poc_reference.zig`.

These are separately measured new data with profiling enabled, not mixed
with previous timings. CPU phase times may overlap and are not additive
with wall-clock phases; the report is not an exhaustive wall-time
breakdown. Compile-time function evaluation is part of semantic analysis;
the public time report does not isolate all comptime execution.

## Results (median [min–max], 3 sessions per case)

| Variant | Cold (s) | Real edit (s) | Unchanged server update (s) | Execution (s) | Size (bytes) |
|---|---:|---:|---:|---:|---:|
| Engine ReleaseFast LLVM | 18.481 [16.705–20.417] | 8.515 [8.434–11.864] | 8.241 [6.847–9.107] | 0.186 [0.164–0.305] | 255,160 |
| Engine ReleaseFast native | 8.654 [8.160–9.150] | 0.030 [0.021–0.033] | 0.015 [0.014–0.021] | 0.897 [0.661–1.033] | 3,207,168 |
| Engine Debug LLVM | 17.022 [15.858–20.324] | 6.145 [4.008–6.653] | 6.307 [4.950–6.837] | 0.746 [0.649–1.075] | 4,501,728 |
| Engine Debug native | 11.886 [9.412–12.693] | 0.096 [0.072–0.101] | 0.017 [0.013–0.038] | 0.983 [0.814–1.219] | 28,995,584 |
| Engine ReleaseFast LLVM, Init.Minimal | 15.569 [14.703–16.886] | 7.995 [7.746–9.845] | 8.810 [7.822–9.210] | 0.263 [0.196–0.410] | 244,104 |
| Tiny CLI ReleaseFast LLVM, Init | 17.416 [16.534–19.183] | 9.027 [8.496–9.603] | 7.185 [6.732–9.575] | — | 238,088 |
| Tiny CLI ReleaseFast LLVM, Init.Minimal | 15.492 [13.722–17.208] | 6.680 [6.599–7.760] | 7.106 [6.443–7.416] | — | 226,824 |

The current release build still spends seconds recompiling even when the
compiler server has retained its state. The self-hosted x86_64 backend
changes the latency of editing the same engine by orders of magnitude:

- ReleaseFast native cold 8.65 s; edited **30 ms** vs **8.51 s** with LLVM.
- Debug native edited **96 ms** vs **6.15 s** with LLVM in Debug.
- ReleaseFast native's runtime median 0.897 s versus LLVM 0.186 s, about
  4.8× slower for this workload; binary 3.21 MB vs 255 KB. That is a strong
  reason to keep LLVM for release builds. Debug native and LLVM must not be
  compared to optimized release as equivalent runtime modes.
- Init.Minimal reduces release build median from 18.48 to 15.57 s and
  engine executable from 255,160 to 244,104 bytes, but intervals overlap.
  It is useful when only arguments are needed, not a general replacement
  for full process initialization in real applications.
- Even the CLI without any engine code costs 17.42 s cold with full Init.
  The overhead is emphatically not proportional to the engine LOC.

## Internal phases

| Engine case | Cold file wall (s) | Cold declaration wall (s) | Cold LLVM emit (s) | Cold link flush (s) | Edited LLVM emit (s) | Edited sema CPU (ms) |
|---|---:|---:|---:|---:|---:|---:|
| Engine ReleaseFast LLVM | 2.044 | 1.060 | 8.478 | 0.044 | 8.447 | 3.01 |
| Engine ReleaseFast native | 1.997 | 6.574 | 0.000 | 0.000 | 0.000 | 1.31 |
| Engine Debug LLVM | 1.612 | 2.464 | 6.251 | 0.070 | 6.048 | 1.83 |
| Engine Debug native | 1.996 | 9.837 | 0.000 | 0.011 | 0.000 | 1.91 |
| Engine ReleaseFast LLVM, Init.Minimal | 2.128 | 0.789 | 7.801 | 0.041 | 7.933 | 1.80 |

On a real ReleaseFast LLVM edit, median sema CPU is about 3 ms, but the
compiler reports 8.447 s in LLVM object emission; final linker flush
is 45 ms. On an explicit unchanged server update, no declarations are
reported for semantic reanalysis, but median LLVM emission is still
8.191 s. The native backend spends 30 ms in total on the real change.
This confirms that incremental analysis is already effective; LLVM emission
is the main cost for incremental successfully emitted LLVM executables.

The cold native profile attributes large amounts to stdlib declarations
(`std.Options.debug_threaded_io` in release and `std.Io.File.SyncError`
in Debug). Those timings may include dependent analysis or waits;
the latter is a simple error-set expression, so these labels are not
proof that those source lines themselves consume seconds of CPU.
In release LLVM, repeated top sema files include `std.Io.Threaded`, the
engine search, and `std.Io.Writer`. The top individual engine declarations
include compile-time Zobrist keys and rays, generally ~0.1 s and ~0.03 s
respectively. Optimizing those alone cannot explain the multiple seconds
in LLVM emission. See [raw per-update samples](results.json) for the phase
values and top files/declarations.

## Whole-artifact cache and real edit

An auxiliary, smaller test uses a new process on every invocation, not the
persistent incremental server. Compare explicit `zig build-exe -femit-bin`
(one complete four-phase observation) with the non-incremental compiler
server's whole-artifact cache (two independent four-phase observations;
the mode used underneath ordinary build-system compilation). Exact
default node counts are executed after every invocation. No previous
timings are mixed.

| Mode | Cold (s) | Unchanged (s) | Real edit (s) | Unchanged after edit (s) |
|---|---:|---:|---:|---:|
| Direct, one sample | 16.678 | 7.885 | 8.498 | 10.262 |
| Whole cache, median of two | 14.738 | 0.0207 | 8.461 | 0.0097 |

All four unchanged whole-cache invocations reported an actual cache hit,
with individual times **9–29 ms**; neither real edit hit the cache.
The full-build bootstrap attempt with Zig 0.17.1's old
`--global-cache-dir` command-line option proved incompatible
(the maker rejected it after a long cold initialization).
For that reason this is a measured compiler-level artifact-cache result,
**not** an end-to-end cold or cached `zig build` benchmark.
The published [cache script](cache.py) uses the supported compiler protocol,
not the rejected option on `zig build`. The usual `zig build` cache mechanism
is documented by Zig; the actual overall build graph latency is unmeasured.
See [raw cache results](cache_results.json).

### Comment-only source edit

A focused reproduction with the tiny Init.Minimal CLI changed only a
comment after the real edit, with the compiler server alive. The single
diagnostic run took **7.583 s**, of which **7.536 s** was LLVM object
emission. It reported **zero declarations reanalyzed and zero semantic
analysis CPU time**, with output unchanged (BENCH:31). Explicit unchanged
update then took 6.479 s (6.428 s LLVM emission). This confirms that the
avoidable-looking path occurs even after a genuine source file write that
changes only a comment, not merely an artificial unchanged update.
Single targeted observation, not a population timing estimate.
[Reproduction samples](comment_results.json) and `study.py --comments`
are included.

## Practical conclusion and possible contribution

Zig's [official development log](https://ziglang.org/devlog/2026/) and
[0.16 release notes](https://ziglang.org/download/0.16.0/release-notes.html)
already explain that incremental compiler analysis cannot avoid the
expensive LLVM object emission when new output is needed. Our measurement
substantiates that on this engine rather than inventing a compiler bug.
For a development loop on Linux x86_64, use a persistent build/watch,
normally Debug with the native backend; verify the optimized LLVM release
as a separate step. For normal repeated commands, the build system's
artifact cache is a separate mechanism from incremental compiler state.

The official [current build documentation](https://ziglang.org/documentation/master/build.html#Incremental-Compilation)
lists incremental native x86_64 ELF support and limitations on macOS and
AArch64. Do not extrapolate our sub-100-ms Linux results to a Mac mini M4.
Test its actual stable toolchain separately. Linux is the only measured
host in this study.

A narrowly scoped upstream investigation would determine whether object
emission can be skipped on a compiler-server update that changes no
reachable declarations or LLVM IR, while respecting target/link inputs
and confirming artifact validity. The unchanged and comment-only updates demonstrate
the remaining cost on 0.17.1; it does not establish that the normal cached build
workflow has the same problem or that an equivalent optimization is not
already in development. Check the latest development branch before proposing a patch; the incremental analysis/LLVM emission limitation is already documented, and this experiment does not yet prove that skipping emission is safe for every input or already absent from master. No upstream change or issue has been submitted.
