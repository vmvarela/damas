# Blood and Rust fixed-depth engine POCs

Two additive experiments against the existing Zig, Nim and Go POCs, not a production port. Base: `poc/go-core-port` at `4dfb2297b3fb5ff40c235afb39b486f886c9ee60`; the previous implementations are unmodified. The comparison uses the Zig engine in that branch rather than an unrelated newer master revision.

## Scope and implementation

- English and Spanish draughts on 32 playable squares; mandatory capture, complete capture chains, Spanish flying kings and quantity/quality laws, promotion, board ASCII and move legality.
- Deterministic SplitMix64 Zobrist keys (like Nim/Go), incremental hashing, a fresh depth-preferred 65,536-slot transposition table, material/positional evaluation, fixed-depth negamax alpha-beta, move ordering, repetition, 80-ply draw detection and mate score normalization.
- No third-party Blood packages. Fixed-size arrays and a compact 32-byte board keep move storage bounded, rather than allocating a vector at every node. `Vec` owns the table and `Map` holds repetition history. Ordinary parameters borrow; the context and table are mutated explicitly. Pure rule/evaluation functions contain no host effects. The CLI declares its I/O/environment effects and typed errors; `@derive(Copy, Eq)` generates appropriate value semantics.
- Rust uses a compact typed board and move, fixed-capacity arrays, compile-time ray/key tables, standard-library Vec and borrowed HashMap history, safe slice operations, stable move ordering and Result for no moves. The library forbids unsafe code; there are no external crates. Source is formatted with default rustfmt.
- The reference's 256-move capacity and TT clock/repetition caveats are retained. The POC is not a full rules proof. Timed iterative deepening, game object/history management, cancellation, UI, LLM, WebSocket, WASM production ABI and packaging are outside scope, exactly as with the previous POCs.

## Reproduce

Install the tested toolchain versions:

- [Blood 0.0.26](https://github.com/anomalyco/blood/releases/tag/v0.0.26), released Linux archive verified by SHA-256; official [skill](https://github.com/anomalyco/blood/tree/v0.0.26/skills/blood) and bundled language/ownership/effects/performance guides consulted. Blood needs Clang 16+ (Linux measurement: Debian Clang 19.1.7), and its matching packaged std store.
- [Zig 0.17.0](https://ziglang.org/download/), [Go 1.27.5](https://go.dev/dl/), [Nim 2.4.2](https://nim-lang.org/install.html) with GCC 14.2.0, [Rust 1.101.0](https://www.rust-lang.org/tools/install) (stable, released 2026-12-24, Cargo and rustc verified), Git, GNU time and Python 3 (standard library only). Put binaries on PATH, or pass their absolute locations below. On Linux set `BLOOD_CC` to Clang if needed.

From the repository root:

```sh
rustup component add rustfmt clippy
rustup target add aarch64-unknown-linux-gnu aarch64-apple-darwin x86_64-pc-windows-gnu
sh poc/blood/test.sh
python3 poc/blood/linecount.py
python3 poc/blood/benchmark.py --rounds 30 --trials 9 --build-trials 3
python3 poc/blood/portability.py --rust-windows-linker x86_64-w64-mingw32-gcc-posix
```

The benchmark script currently measures on a Linux host (GNU time reports the executable’s peak RSS in KiB). It first builds a clean release and briefly changes the default comparator iteration count in a temporary copy for an incremental rebuild, then restores the original binary. All five commands take explicit iteration counts, so the change measures real incremental compilation without changing the workload or the user's source tree. Fresh per-trial caches include all compiler build-cache initialization: the installed standard-library/toolchain payload is not downloaded in the timed phase. Build caches are not shared across languages/trials. The measured executable is stripped and baseline-targeted when supported: Zig `ReleaseFast -mcpu baseline -fstrip`, Nim `-d:release --passL:-s`, Go `GOAMD64=v1 CGO_ENABLED=0 -buildvcs=false -trimpath -ldflags="-s -w"`, Blood `BLOOD_CPU=generic --release --opt=3`, Rust `cargo build --release --locked --offline` with `strip = true` and `RUSTFLAGS="-C target-cpu=x86-64"`. Cargo target directory is fresh per trial, and the built executable is copied outside the timed interval. These are equivalent release intent, **not identical checks**: Blood retains checked arithmetic and bounds; Go and Nim also retain toolchain-specific checks; Rust release retains bounds checks but defaults to wrapping arithmetic on integer overflow, and Zig ReleaseFast removes runtime safety checks.

Seven reference cases must agree on origin, target, capture count, score and node count. The execution benchmark invokes 30 rounds of three identical depth-five positions (English opening, Spanish opening, Spanish flying king); a fresh TT is created for each search by every implementation. The order of languages rotates across trials, with one warm-up per executable. Wall time includes process startup and all initialization; no concurrent benchmark or compilation workload is launched by this harness. Each row reports median and min–max (raw samples and median absolute deviations are in `results.json`). Cloud scheduling and cache/allocator differences are real sources of dispersion; these are not universal language speed rankings.

`portability.py` attempts linked executables from Linux for AArch64 Linux, AArch64 macOS and x86-64 Windows. It distinguishes a linkable artifact from native execution. Rust Windows GNU additionally needs MinGW-w64 (Debian package gcc-mingw-w64-x86-64-posix); without the optional linker flag the script tries the Zig C driver first. `native_smoke.py` separately downloads the verified Blood release for the host, runs tests/check/lint, builds and executes a smoke benchmark. The experimental CI uses standard Linux, macOS and Windows runners for Blood and Rust, not those results for performance comparisons. Rust CI runs default rustfmt, Clippy with warnings denied, and release tests including the actual CLI.

## Correctness

The unchanged Zig core/game aggregate passed 75 tests; Nim passed 11 rules + 9 search tests; Go passed 12 tests; Blood passed 13 native release tests, including 320 deterministic playout iterations (restarting terminal games), incremental hashes, capture quantity/quality, promotion, repetition, evaluation, seven exact fixtures and typed no-moves failure. The Rust POC passed 11 tests (10 engine cases and a CLI integration test), formatting and Clippy. The seven comparator fixtures match across the five actual optimized binaries. These are different native-suite sizes, not a measure of equivalent coverage; the seven shared cases and identical benchmark node counts provide the cross-language comparison. Further differential generation/edge cases would be necessary before switching the engine.

[Native Blood workflow](https://github.com/vmvarela/damas/actions/runs/52611795361): all three hosts (Linux x64, macOS ARM64, Windows x64) passed the 13 tests, check, lint, optimized build and one-round 3,573-node smoke. The first Windows run failed in the harness from a case-sensitive environment-variable lookup; normalized the variable name and reran successfully. This was not an engine failure. The [extended Blood/Rust workflow](https://github.com/vmvarela/damas/actions/runs/52616863573) also passed all six native jobs (Linux, macOS ARM64 and Windows for both languages), including Rust formatting, Clippy and the actual CLI integration test.

## Results (measured on 29 December 2026)

One Linux x86-64 cloud host, Intel Xeon Platinum 8370C @ 2.80 GHz, 9 logical CPUs available, kernel 6.18.64, glibc 2.41. All 15 clean + 15 incremental builds succeeded; nine timed executions per language succeeded (45 total). The host was reprovisioned after the four-language study, so the five comparators were rebuilt and measured together from scratch. No previous timing samples were mixed. The [four-language report](https://github.com/vmvarela/damas/blob/2a4325d03b863cfe94e68d1c9f93cafd9baa207e/poc/blood/README.md) remains available in history.

| Metric (median [min–max]) | Zig 0.17.0 | Nim 2.4.2 | Go 1.27.5 | Blood 0.0.26 | Rust 1.101.0 |
|---|---:|---:|---:|---:|---:|
| Core source LOC | 736 | 612 | 822 | 449 | 648 |
| Test source LOC (scope suites) | 908 | 271 | 357 | 160 | 240 |
| Comparator LOC | 65 | 61 | 111 | 72 | 85 |
| POC manifest/config LOC | 0 | 0 | 2 | 6 | 7 |
| Clean build, seconds | 36.67 [29.27–45.66] | 9.53 [7.15–9.57] | 24.43 [15.06–41.25] | 16.02 [8.90–17.67] | 3.86 [3.37–4.19] |
| Incremental build, seconds | 25.42 [16.45–34.99] | 4.45 [2.32–5.76] | 0.53 [0.39–1.31] | 3.00 [2.25–3.47] | 0.74 [0.72–0.94] |
| Execution, seconds (107,190 nodes) | 0.672 [0.247–0.919] | 1.214 [0.578–1.822] | 0.786 [0.605–0.963] | 0.341 [0.313–0.864] | 0.345 [0.188–0.482] |
| Nodes/s (median wall time) | 159,573 | 88,276 | 136,382 | 313,960 | 310,672 |
| Peak RSS, KiB | 2632 [2564–2632] | 10368 [10368–10496] | 12192 [10940–13352] | 5412 [5376–5412] | 3116 [3020–3156] |
| Optimized executable, bytes | 284,440 | 97,048 | 1,568,928 | 165,632 | 384,008 |
| Third-party language packages | 0 | 0 | 0 | 0 | 0 |

**LOC definition.** Nonblank, noncomment physical source lines (including declarations/brackets), excluding generated code/dependencies. For Zig, the previous line counter reported 788 core lines including 22 lines of the timed-search entrypoint and 30 lines of helpers used only by tests. Those named functions are excluded/reclassified here to improve scope parity; shared timer/cancellation branches remain. Zig test LOC counts embedded tests in the six core modules and the test aggregator, not the additional game/timer modules reached by the 75-test aggregate. The comparator column is separate from the core. Standalone Zig/Nim comparators need no manifest; Go uses go.mod; Blood has package.blood and a one-line lint config; Rust uses Cargo.toml (the generated Cargo.lock does not count). Rust was formatted by default rustfmt. Existing full-app Zig build files (136 nonblank/noncomment lines) are broader than this scope. The previous Nim/Go and shared Blood/Rust native CI definitions have different scopes (including previous web tests), so they are not added to the core count. The common benchmark/cross/test harness is not engine source.

**Interpretation.** Blood is still the most concise: 449 lines, 31% fewer than Rust and 39% fewer than scope-adjusted Zig. Rust is about 12% shorter than Zig, 21% shorter than Go, and 6% longer than Nim. Rust had the fastest clean build; Go retained the quickest incremental build. Rust and Blood were effectively tied on median execution time (0.345 vs 0.341 s); their ranges overlap, and Zig had the smallest RSS. Rust uses about 42% less resident memory than Blood in this run, with a larger executable. Nim again produced the smallest binary. Do not equate exact relative timings to inherent language performance: the previous run's Zig median was 0.350 s, versus 0.672 s in the five-way run. Host contention/allocator differences are substantial, and individual execution ranges overlap. The workload and node count are exactly equal; move layout, standard-library precompilation, hashing, allocation/GC and retained safety checks differ. Official prebuilt toolchain/standard library installation is excluded from all build timings, which is an advantage of toolchains shipping precompiled libraries. The clean-build comparison measures cold application builds, not compiler bootstrap.

## Qualitative assessment (not a benchmark)

| Language | Clarity and maintainability | Toolchain and AI-assisted development |
|---|---|---|
| Zig | Explicit layout, allocation and errors; excellent control of binaries and deployment. More ceremony for bounded arrays, integer conversions and I/O. Existing production engine and distribution are already here. | One integrated compiler/linker and strong cross-target workflow. Agents need the exact version's standard-library API (0.x changes); previous work and tests provide substantial context. |
| Nim | Concise high-level syntax, value semantics and native compilation through C. Good fit for small engines; generated C/toolchain and memory-management modes require attention. | Stable 2.x ecosystem; comparatively fewer examples/models' prior knowledge. Native/JS options are useful, but a C compiler and target libraries are part of cross-building. |
| Go | Straightforward explicit control flow and standard-library collections; repetitive type/error handling accounts for more source lines. GC/runtime costs are visible in a standalone binary. | Mature, strong compatibility commitment, integrated formatter/test runner and direct CGO-disabled cross builds. Familiar to agents and maintainers. |
| Rust | Memory-safe ownership and borrowing, exhaustive enums and Result, compact value types, expressive iterator operations and compile-time geometry. Standard formatting makes physical LOC less compact than Blood. No GC and the core forbids unsafe code. | Stable language/toolchain with Cargo, rustfmt, Clippy and a broad library ecosystem. Familiar patterns and diagnostic compiler feedback are useful for agent implementations; cross linking still needs target tools/libraries. |
| Blood | The most compact core in this experiment: borrow-by-default parameters, typed failures/effects, value structs and derives are useful. Pattern matching and no manual lifetime plumbing keep the engine readable. | The bundled official skill and compiler feedback materially helped this implementation. The model still needed syntax/ownership corrections (refinement types are not aliases, tuple equality is limited, private methods are file-local), and Clang/SDK setup is separate. Version 0.0.26 is **pre-alpha** according to its own skill, with no promised pre-1.0 backwards compatibility. |

The Blood lint configuration permits `unwired_export` only because the public board/legality functions are part of the POC's library contract but the narrow search comparator has no reason to invoke them. Other normal checks remain enabled. This is not a controlled experiment in agent productivity: the prior ports were written in other sessions, and no comparable token, human editing time or defect-fix cost was captured. The observations above are qualitative.

[Go 1 compatibility](https://go.dev/doc/go1compat), [Nim manual](https://nim-lang.org/docs/manual.html), [Zig overview](https://ziglang.org/learn/overview/), [Rust book](https://doc.rust-lang.org/book/) and [Blood official guide/skill](https://github.com/anomalyco/blood/tree/v0.0.26/skills/blood) provide the maturity context. Blood's release was published 2026-12-28 and is the latest published release as of this evaluation; a release tag is not a guarantee of API stability. Blood's official [Windows bootstrap notes](https://github.com/anomalyco/blood/blob/v0.0.26/docs/windows-bootstrap.md) call Windows experimental and require the MSVC/Windows SDK toolchain.

## Recommendation

Keep the existing production Zig implementation. Blood is worth retaining as a small isolated experiment because its concision and native correctness are real, and the typed effect/ownership model is attractive. It is not yet a substitute for Zig's integrated cross-target distribution or Go's stable compatibility/tooling. Nim provides a compelling compact native alternative; Rust is a credible mature choice for a new native engine when memory-safe systems code and integrated testing are priorities. However, a rewrite of damas would carry migration and packaging cost without a demonstrated production feature benefit. A future migration decision requires broader differential coverage, production WASM/browser integration, timed search/cancellation, architecture/package validation and stability evidence. Do not equate the fixed-depth comparator with a complete damas port.

## Portability (measured)

All five optimized Linux x86-64 comparators ran locally. The cross builds for Zig, Nim, Go and Blood were retained from the previous unchanged four-language POC; Rust was tested from the new Linux x86-64 host of the same CPU model; "linked" means a real executable with the expected architecture/file format identified by `file`, not executed on that OS. See `portability.json` for raw linker diagnostics.

| Target | Zig (own toolchain) | Nim (Zig C cross-driver) | Go (CGO disabled) | Blood (Clang 19) | Rust (target std + cross-linker) |
|---|---|---|---|---|---|
| Linux ARM64 | Linked ELF | Linked ELF | Linked ELF | Link failed: target glibc CRT/sysroot missing | Linked ELF (Zig C driver) |
| macOS ARM64 | Linked Mach-O | Linked Mach-O | Linked Mach-O | Link failed: host ELF linker rejects Mach-O invocation | Linked Mach-O (Zig C driver; SDK lookup warning) |
| Windows x64 | Linked PE | Linked PE | Linked PE | Link failed: Windows SDK/MSVC import libraries missing | Linked PE (MinGW-w64 14-posix; Zig driver failed) |

Blood got as far as the native linker on each foreign target. These failures establish the missing cross-toolchain requirements of this environment, **not an intrinsic inability of Blood to cross-compile** with appropriate target SDKs/sysroots. We did not install those target SDKs or test a custom Zig-as-Blood-linker workaround. For this use case Zig and Go delivered the lowest-friction cross builds; Nim needed a separate C cross-driver (Zig); Rust needed target std installations and external cross-linkers (Zig and MinGW). Native Blood passed all three OS runners including Windows with the environment/SDK initialized. Rust linked Linux ARM64 and macOS ARM64 using Zig as its C driver (macOS emitted an SDK-lookup warning but produced a Mach-O). Zig-as-linker for Rust Windows GNU failed to locate synchronization, pthread and msvcrt libraries; installing MinGW-w64 14-posix and selecting it as Cargo linker produced the PE successfully, with the original failure preserved in portability.json. Rust native Windows CI also passed (host toolchain), which is distinct from running the cross-produced GNU ABI binary.

The existing [Go POC workflow on the base commit](https://github.com/vmvarela/damas/actions/runs/48149037762) had passing native Go Linux/macOS/Windows jobs, native three-language parity and browser checks. The [Nim workflow](https://github.com/vmvarela/damas/actions/runs/48149037514) passed macOS and Node; its Linux/Windows/parity jobs failed in the Nim setup action before testing. The local Linux Nim tests and the three cross-linked Nim artifacts here are additional evidence, not a claim that the earlier Windows native tests ran.

Build dependencies: all five engine comparators use their standard libraries only (zero third-party language packages). Zig and Go produced static native ELF binaries in the tested configuration; Nim and Blood linked the system libc dynamically; Rust linked libc and libgcc_s dynamically (plus the ELF loader). Nim needs a C compiler, Rust needs a native linker/target standard library, and Blood needs Clang plus its standard-library store; Blood's Windows native link also uses the installed SDK/toolchain. Executable sizes in the benchmark are therefore file sizes, not sums of the host runtime libraries and compiler installations.
