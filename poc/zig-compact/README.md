# Compact Zig fixed-depth POC

An isolated alternative implementation with the same fixed-depth scope as the
seven-language comparison. No original engine files are modified.

Main design differences: one compile-time ray table for quiet moves, captures
and evaluation; one capture generator for both variants; value-copy moves
and a 32-bit visited mask; one quantity/quality score with stable deduplication;
standard slices for move equality; a single traversal for evaluation; one
alpha-beta child loop; the original deterministic Zig Zobrist keys; explicit
ownership of a fresh fixed-size transposition table. The fixed-depth POC does
not implement the original production timer, cancellation, game object or ABI.

Run from repository root with Zig 0.17.0, LDC 1.43.0, Python 3 and GNU time:

```sh
python3 poc/zig-compact/verify.py
python3 poc/blood/linecount.py
python3 poc/blood/benchmark.py --languages zig compact d --output poc/zig-compact/results.json
python3 poc/zig-compact/cross.py
python3 poc/zig-compact/compile_probe.py
```

All existing seven-language results stay in
[the original report](../blood/README.md). The compact benchmark uses a separate
file and a fresh same-host baseline. See the differential tests for the shared
scope and deterministic comparisons against the original.

## Results (30 December 2026)

Both Zig implementations use Zig 0.17.0, `-O ReleaseFast -mcpu baseline -fstrip`;
D uses LDC 1.43.0 with `-O3 -release -boundscheck=on -mcpu=x86-64 -L=-s`.
Native differential tests run at ReleaseSafe, independently of the release
benchmark. All three are measured on one fresh Linux x86-64 host (Intel Xeon
Platinum 8370C, 9 logical CPUs, glibc 2.41); no previous timings were mixed.
Three cold builds and three after-edit rebuilds each (18 total), nine rotated
execution trials each (27 total), and 107,190 nodes per invocation. Both Zig
implementations use the same allocator, search workload and hash keys. D has
different deterministic keys and a GC-allocated table; its bounds checks are on.
The common seven fixture tuples agree exactly.

| Metric (median [min–max]) | Original Zig | Compact Zig | D (LDC) |
| --- | ---: | ---: | ---: |
| Core source LOC | 736 | 383 | 338 |
| Test source LOC (scope suites) | 908 | 150 | 149 |
| Comparator LOC | 65 | 46 | 66 |
| POC manifest/config LOC | 0 | 0 | 0 |
| Clean build, seconds | 14.81 [13.73–18.49] | 13.03 [10.21–14.02] | 2.76 [2.74–3.20] |
| After-edit rebuild, seconds | 8.90 [6.71–11.39] | 6.00 [5.60–8.63] | 2.98 [2.89–3.81] |
| Execution, seconds (107,190 nodes) | 0.166 [0.129–0.318] | 0.123 [0.115–0.278] | 0.192 [0.180–0.308] |
| Peak RSS, KiB | 2,632 [2,628–2,632] | 2,628 [2,624–2,628] | 5,896 [5,732–5,904] |
| Optimized executable, bytes | 284,440 | 254,328 | 980,520 |

**LOC:** compact rules.zig 227 + search.zig 156, counted after default `zig fmt`,
ignoring comments/blank lines; tests.zig 146 + the four-line original-engine
test adapter. CLI and build/verification harnesses are separate. The original
736 is the previous adjusted count, excluding test-only helpers and the timed
entrypoint but retaining shared timer/cancellation branches that the new
fixed-depth implementation omits. D's 338 lines are in its manually compact
style, not Zig formatting. Code size is not a language-intrinsic property.

The compact engine reduces measured core LOC by **48.0%** and is only 45 lines
(13.3%) longer than D. Its median clean build is 12% shorter than the original
Zig, its after-edit rebuild 33% shorter, its execution 26% shorter, and its
binary 11% smaller. Peak RSS is effectively unchanged between the two Zig
variants. The compact Zig median execution is also 36% shorter than D's, with
a smaller executable and RSS, but execution ranges overlap. The total sample
dispersion and MAD are preserved in [results.json](results.json); timings do
not determine intrinsic language performance.

## What was actually removed or consolidated

- Both rule variants share precomputed rays; only the ability to fly differs.
  There is no separate single-step versus flying-king capture routine.
- Captures, quiet moves, and evaluation share board geometry. A reusable quiet
  ray gives legal destinations and mobility, and common equality compares just
  the active capture slice.
- Capture recursion carries the entire value-type move and a bitmask of visited
  landings, rather than separately mutating counters, arrays and a visited list.
- Quantity and quality are combined into one score (16 per captured piece,
  plus the number of captured kings); filtering and deduplication are one pass
  after finding the best score. Like the reference, the 256-move buffer is
  bounded and truncates on overflow; this is not a proof of all positions.
- One evaluation pass replaces separate material, mobility, promotion and edge
  scans. One alpha-beta child loop serves root and recursive search, with the
  TT, path and node count tracked in a compact context.
- Pure-by-construction rule functions and explicit allocator ownership; no
  anonymous dynamic allocation at each move. Retain the original Xoshiro-based
  Zobrist keys for exact differential comparison, not D's SplitMix keys.

This is not only the result of deleting comments or compressing formatting.
Zig can support a much simpler model; D still saves some syntax with its native
associative arrays, range algorithms and declaration attributes. The original
engine's actual timed APIs and ABI need separate compatibility work before any
production simplification, so do not substitute the POC for it.

## Correctness and portability

The ReleaseSafe test suite passed six test blocks, each exercising multiple
assertions. It checks ordered move lists (including captured-square sequences),
child boards, ASCII, original/recomputed/incremental hashes, seven golden
tuples, evaluation, repetition/clock, capacity and no moves. The two
256-iteration legal playouts and 128 generated mixed-piece boards (both sides,
both variants) add 1,024 move-list/board comparisons, plus seven fixtures.
Fixed-depth searches are compared to the unmodified original at regular
intervals during the playouts (64 sampled depth-four searches, plus fixtures
and boundary tests), including scores, move chains, depths and node counts.
The original reference files are copied only for the test adapter; no
production changes. `zig fmt --check` passed.

[Native CI](https://github.com/vmvarela/damas/actions/runs/52674972876) passed
all 15 jobs, including compact Zig tests and release executable on Linux x64,
macOS ARM64 and Windows x64. From Linux, compact Zig linked an actual Linux
ARM64 ELF, macOS ARM64 Mach-O and Windows x64 PE using the integrated Zig
toolchain; see [portability.json](portability.json). Cross artifacts were
identified by file format, not executed on their target OS. Native execution is
separate. No third-party packages.

## Compilation-time observation

A separate no-engine probe on the same host builds an eight-line CLI that
uses the same process-argument iterator, integer parsing and debug-printing.
With the same Zig optimization/strip/target flags and isolated fresh caches,
three trials gave median **10.40 s** clean (10.15–13.03 s), 7.57 s after a real
edit (6.64–8.12 s), and 6.48 s re-invoking the compiler unchanged (6.13–6.63 s).
[Probe source and script](compile_probe.py) · [Raw samples](compile_probe.json).
The probe is illustrative rather than a precise phase breakdown: even a
tiny comparable CLI has substantial compilation overhead and load can vary
between runs. It would be incorrect to subtract these times to assign exact
seconds to the engine or to the standard library.

D remains quicker to compile even though the compact Zig POC is similar in code
size. Our compilation-cross test used Zig cc for D's Unix links, but D's
benchmarked **native** compile used LDC directly with prebuilt Phobos/druntime.
Zig's native compile includes code generation, standard-library/CLI code,
linking and cold compiler cache setup, whereas Zig cc, when used as a
cross-linker/driver, does not compile D source. After-edit rebuild times are
real changed-source builds (not no-op cache hits); D's compiler rebuilds the
module set directly. Code size alone does not predict total compilation time.

## Compiler follow-up

[Zig 0.17.1 time-report study](compiler/README.md): 21 independent compiler-server sessions, 63 instrumented updates, backend and artifact-cache comparisons, and a comment-only LLVM re-emission reproduction. This experiment is separate from the historical engine measurements above.

## Recommendation

This isolates the effect of simplifying design: the same language performs a
much more compact task-specific implementation, agreeing with the old engine
on differential cases and preserving the distribution advantage. D has a
small remaining concision advantage and a substantial build-time advantage.
Keep Zig for existing damas; consider targeted simplification of the production
engine only with its full API and regression suite, not a rewrite justified by LOC.
