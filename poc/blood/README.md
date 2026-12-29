# Blood fixed-depth engine POC

An additive experiment against the existing Zig, Nim and Go POCs, not a production port. Base: `poc/go-core-port` at `4dfb2297b3fb5ff40c235afb39b486f886c9ee60`; the previous implementations are unmodified. The comparison uses the Zig engine in that branch rather than an unrelated newer master revision.

## Scope and implementation

- English and Spanish draughts on 32 playable squares; mandatory capture, complete capture chains, Spanish flying kings and quantity/quality laws, promotion, board ASCII and move legality.
- Deterministic SplitMix64 Zobrist keys (like Nim/Go), incremental hashing, a fresh depth-preferred 65,536-slot transposition table, material/positional evaluation, fixed-depth negamax alpha-beta, move ordering, repetition, 80-ply draw detection and mate score normalization.
- No third-party Blood packages. Fixed-size arrays and a compact 32-byte board keep move storage bounded, rather than allocating a vector at every node. `Vec` owns the table and `Map` holds repetition history. Ordinary parameters borrow; the context and table are mutated explicitly. Pure rule/evaluation functions contain no host effects. The CLI declares its I/O/environment effects and typed errors; `@derive(Copy, Eq)` generates appropriate value semantics.
- The reference's 256-move capacity and TT clock/repetition caveats are retained. The POC is not a full rules proof. Timed iterative deepening, game object/history management, cancellation, UI, LLM, WebSocket, WASM production ABI and packaging are outside scope, exactly as with the previous POCs.

## Reproduce

Install the tested toolchain versions:

- [Blood 0.0.26](https://github.com/anomalyco/blood/releases/tag/v0.0.26), released Linux archive verified by SHA-256; official [skill](https://github.com/anomalyco/blood/tree/v0.0.26/skills/blood) and bundled language/ownership/effects/performance guides consulted. Blood needs Clang 16+ (Linux measurement: Debian Clang 19.1.7), and its matching packaged std store.
- [Zig 0.17.0](https://ziglang.org/download/), [Go 1.27.5](https://go.dev/dl/), [Nim 2.4.2](https://nim-lang.org/install.html) with GCC 14.2.0, Git, GNU time and Python 3 (standard library only). Put binaries on PATH, or pass their absolute locations below. On Linux set `BLOOD_CC` to Clang if needed.

From the repository root:

```sh
sh poc/blood/test.sh
python3 poc/blood/linecount.py
python3 poc/blood/benchmark.py --rounds 30 --trials 9 --build-trials 3
python3 poc/blood/portability.py
```

The benchmark script currently measures on a Linux host (GNU time reports the executable’s peak RSS in KiB). It first builds a clean release and briefly changes the default comparator iteration count in a temporary copy for an incremental rebuild, then restores the original binary. All four commands take explicit iteration counts, so the change measures real incremental compilation without changing the workload or the user's source tree. Fresh per-trial caches include all compiler build-cache initialization: the installed standard-library/toolchain payload is not downloaded in the timed phase. Build caches are not shared across languages/trials. The measured executable is stripped and baseline-targeted when supported: Zig `ReleaseFast -mcpu baseline -fstrip`, Nim `-d:release --passL:-s`, Go `GOAMD64=v1 CGO_ENABLED=0 -buildvcs=false -trimpath -ldflags="-s -w"`, Blood `BLOOD_CPU=generic --release --opt=3`. These are equivalent release intent, **not identical checks**: Blood retains checked arithmetic and bounds; Go and Nim also retain toolchain-specific checks; Zig ReleaseFast removes runtime safety checks.

Seven reference cases must agree on origin, target, capture count, score and node count. The execution benchmark invokes 30 rounds of three identical depth-five positions (English opening, Spanish opening, Spanish flying king); a fresh TT is created for each search by every implementation. The order of languages rotates across trials, with one warm-up per executable. Wall time includes process startup and all initialization; no concurrent benchmark or compilation workload is launched by this harness. Each row reports median and min–max (raw samples and median absolute deviations are in `results.json`). Cloud scheduling and cache/allocator differences are real sources of dispersion; these are not universal language speed rankings.

`portability.py` attempts linked executables from Linux for AArch64 Linux, AArch64 macOS and x86-64 Windows. It distinguishes a linkable artifact from native execution. `native_smoke.py` separately downloads the verified Blood release for the host, runs tests/check/lint, builds and executes a smoke benchmark. The experimental CI uses standard Linux, macOS and Windows runners, not those results for performance comparisons.

## Correctness

The unchanged Zig core/game aggregate passed 75 tests; Nim passed 11 rules + 9 search tests; Go passed 12 tests; Blood passed 13 native release tests, including 320 deterministic playout iterations (restarting terminal games), incremental hashes, capture quantity/quality, promotion, repetition, evaluation, seven exact fixtures and typed no-moves failure. The seven comparator fixtures also match across the four actual optimized binaries. These are different native-suite sizes, not a measure of equivalent coverage; the seven shared cases and identical benchmark node counts provide the cross-language comparison. Further differential generation/edge cases would be necessary before switching the engine.

[Native Blood workflow](https://github.com/vmvarela/damas/actions/runs/52611795361): all three hosts (Linux x64, macOS ARM64, Windows x64) passed the 13 tests, check, lint, optimized build and one-round 3,573-node smoke. The first Windows run failed in the harness from a case-sensitive environment-variable lookup; normalized the variable name and reran successfully. This was not an engine failure.

## Results (measured on 29 December 2026)

One Linux x86-64 cloud host, Intel Xeon Platinum 8370C @ 2.80 GHz, 9 logical CPUs available, kernel 6.18.64, glibc 2.41. All 12 clean + 12 incremental builds succeeded; 9 timed executions per language succeeded. The runtime samples below were repeated with GNU time after detecting a Python-parent RSS floor in the first measurement. Pristine release artifacts were rebuilt with identical flags, their sizes and all golden cases checked again. The initial wall-time samples are preserved separately in the JSON; its unreliable RSS readings are not used.

| Metric (median [min–max]) | Zig 0.17.0 | Nim 2.4.2 | Go 1.27.5 | Blood 0.0.26 |
|---|---:|---:|---:|---:|
| Core source LOC | 736 | 612 | 822 | 449 |
| Test source LOC (core) | 908 | 271 | 357 | 160 |
| Comparator LOC | 65 | 61 | 111 | 72 |
| POC manifest/config LOC | 0 | 0 | 2 | 6 |
| Clean build, seconds | 29.36 [27.61–34.92] | 10.08 [9.98–11.52] | 23.83 [19.58–28.80] | 13.52 [11.57–18.62] |
| Incremental build, seconds | 21.26 [19.46–21.86] | 5.43 [2.85–5.79] | 0.67 [0.48–0.76] | 2.33 [2.17–3.68] |
| Execution, seconds (107,190 nodes) | 0.350 [0.241–0.706] | 0.873 [0.674–1.540] | 0.897 [0.535–1.214] | 0.418 [0.284–0.578] |
| Nodes/s (median wall time) | 305,836 | 122,826 | 119,493 | 256,396 |
| Peak RSS, KiB | 2624 [2564–2628] | 10496 [10240–10496] | 13440 [12192–15036] | 5404 [5376–5412] |
| Optimized executable, bytes | 284,440 | 97,048 | 1,568,928 | 165,632 |
| Third-party language packages | 0 | 0 | 0 | 0 |

**LOC definition.** Nonblank, noncomment physical source lines (including declaration/bracket lines), no generated code/dependencies. For Zig, the previous line counter reported 788 core lines including 22 lines of the timed-search entrypoint and 30 lines of helpers used only by tests. Those named functions are excluded/reclassified here to improve scope parity; shared timer/cancellation branches remain. Zig test LOC counts embedded tests in the six core modules and the test aggregator, not the additional game/timer modules reached by the 75-test aggregate. The comparator column is separate from the core. Standalone Zig/Nim comparators need no manifest; Go uses go.mod; Blood has package.blood and a one-line lint config. Existing full-app Zig build files (136 nonblank/noncomment lines) are broader than this scope. The previous Nim/Go and new Blood CI definitions contain 72/117/24 lines respectively, with different scopes (including prior web tests), so they are not added to the core count. The common benchmark/cross/test harness is not Blood engine source.

**Interpretation.** Blood uses 39% fewer core lines than scope-adjusted Zig, 27% fewer than Nim, 45% fewer than Go. Zig had the lowest median wall time and peak RSS. Blood's median execution was about 19% longer than Zig's, with a much smaller native file than Zig or Go, but about twice Zig's peak RSS. Nim had the smallest binary and fastest clean build; Go had the fastest incremental rebuild. Blood was second on median clean/incremental build and runtime. The two timing passes reversed Go/Nim ordering (first medians 0.596/0.813 s; second 0.897/0.873 s); do not infer a robust Go/Nim throughput ranking. The Zig and Blood observed timing ranges also overlap. The result is a workload/implementation/toolchain comparison, not a pure language microbenchmark: move layout, allocation/GC, hashing and retained safety checks differ. The exact node count and seven semantic fixtures rule out a shallower search as an explanation.

## Qualitative assessment (not a benchmark)

| Language | Clarity and maintainability | Toolchain and AI-assisted development |
|---|---|---|
| Zig | Explicit layout, allocation and errors; excellent control of binaries and deployment. More ceremony for bounded arrays, integer conversions and I/O. Existing production engine and distribution are already here. | One integrated compiler/linker and strong cross-target workflow. Agents need the exact version's standard-library API (0.x changes); previous work and tests provide substantial context. |
| Nim | Concise high-level syntax, value semantics and native compilation through C. Good fit for small engines; generated C/toolchain and memory-management modes require attention. | Stable 2.x ecosystem; comparatively fewer examples/models' prior knowledge. Native/JS options are useful, but a C compiler and target libraries are part of cross-building. |
| Go | Straightforward explicit control flow and standard-library collections; repetitive type/error handling accounts for more source lines. GC/runtime costs are visible in a standalone binary. | Mature, strong compatibility commitment, integrated formatter/test runner and direct CGO-disabled cross builds. Familiar to agents and maintainers. |
| Blood | The most compact core in this experiment: borrow-by-default parameters, typed failures/effects, value structs and derives are useful. Pattern matching and no manual lifetime plumbing keep the engine readable. | The bundled official skill and compiler feedback materially helped this implementation. The model still needed syntax/ownership corrections (refinement types are not aliases, tuple equality is limited, private methods are file-local), and Clang/SDK setup is separate. Version 0.0.26 is **pre-alpha** according to its own skill, with no promised pre-1.0 backwards compatibility. |

The Blood lint configuration permits `unwired_export` only because the public board/legality functions are part of the POC's library contract but the narrow search comparator has no reason to invoke them. Other normal checks remain enabled. This is not a controlled experiment in agent productivity: the prior ports were written in other sessions, and no comparable token, human editing time or defect-fix cost was captured. The observations above are qualitative.

[Go 1 compatibility](https://go.dev/doc/go1compat), [Nim manual](https://nim-lang.org/docs/manual.html), [Zig overview](https://ziglang.org/learn/overview/) and [Blood official guide/skill](https://github.com/anomalyco/blood/tree/v0.0.26/skills/blood) provide the maturity context. Blood's release was published 2026-12-28 and is the latest published release as of this evaluation; a release tag is not a guarantee of API stability. Blood's official [Windows bootstrap notes](https://github.com/anomalyco/blood/blob/v0.0.26/docs/windows-bootstrap.md) call Windows experimental and require the MSVC/Windows SDK toolchain.

## Recommendation

Keep the existing production Zig implementation. Blood is worth retaining as a small isolated experiment because its concision and native correctness are real, and the typed effect/ownership model is attractive. It is not yet a substitute for Zig's integrated cross-target distribution or Go's stable compatibility/tooling. Nim provides a compelling compact native alternative, but a rewrite would carry migration and packaging cost without a demonstrated feature benefit. A future migration decision requires broader differential coverage, production WASM/browser integration, timed search/cancellation, architecture/package validation and stability evidence. Do not equate the fixed-depth comparator with a complete damas port.

## Portability (measured)

All four optimized Linux x86-64 comparators ran locally. The following cross builds were attempted from the same Linux x86-64 cloud host; "linked" means a real executable with the expected architecture/file format identified by `file`, not executed on that OS. See `portability.json` for raw linker diagnostics.

| Target | Zig (own toolchain) | Nim (Zig C cross-driver) | Go (CGO disabled) | Blood (Clang 19) |
|---|---|---|---|---|
| Linux ARM64 | Linked ELF | Linked ELF | Linked ELF | Link failed: target glibc CRT/sysroot missing |
| macOS ARM64 | Linked Mach-O | Linked Mach-O | Linked Mach-O | Link failed: host ELF linker rejects Mach-O invocation |
| Windows x64 | Linked PE | Linked PE | Linked PE | Link failed: Windows SDK/MSVC import libraries missing |

Blood got as far as the native linker on each foreign target. These failures establish the missing cross-toolchain requirements of this environment, **not an intrinsic inability of Blood to cross-compile** with appropriate target SDKs/sysroots. We did not install those target SDKs or test a custom Zig-as-Blood-linker workaround. For this use case Zig and Go delivered the lowest-friction cross builds; Nim needed a separate C cross-driver (Zig). Native Blood passed all three OS runners including Windows with the environment/SDK initialized.

The existing [Go POC workflow on the base commit](https://github.com/vmvarela/damas/actions/runs/48149037762) had passing native Go Linux/macOS/Windows jobs, native three-language parity and browser checks. The [Nim workflow](https://github.com/vmvarela/damas/actions/runs/48149037514) passed macOS and Node; its Linux/Windows/parity jobs failed in the Nim setup action before testing. The local Linux Nim tests and the three cross-linked Nim artifacts here are additional evidence, not a claim that the earlier Windows native tests ran.

Build dependencies: all four engine comparators use their standard libraries only (zero third-party language packages). Zig and Go produced static native ELF binaries in the tested configuration; Nim and Blood linked the system libc dynamically. Nim needs a C compiler and Blood needs Clang plus its standard-library store; Blood's Windows native link also uses the installed SDK/toolchain. Executable sizes in the benchmark are therefore file sizes, not sums of the host runtime libraries and compiler installations.
