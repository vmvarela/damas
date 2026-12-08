# Nim 2.4.2 migration POC

This directory is an **additive feasibility experiment**, not an alternative
release, and does not change the production Zig engine or any packaging.
Native tests run on Linux, macOS and Windows; JavaScript smoke tests run in Node.

## What is ported

- `src/board.nim`, `moves.nim`, `rules.nim`: both game variants, capturing
  logic (including Spanish flying kings and quantity/quality filtering),
  board layout, legality and promotion.
- `src/zobrist.nim`: deterministic 64-bit position hashing, side-to-move
  toggling, incremental move update.
- `src/transposition.nim`: depth-preferred direct-mapped transposition table.
- `src/evaluation.nim`: reference Zig material, mobility, promotion and
  structure evaluation, tested against Zig's exact score regressions.
- `src/minimax.nim`: fixed-depth negamax alpha-beta, move ordering,
  transpositions, terminal/stalemate logic, 80-ply draw detection and
  repetition history, mate score normalization.
- `tests/test_rules.nim`, `tests/test_search.nim`: behavioral fixtures,
  invariants, known Zig evaluation scores.
- `src/compare.nim` + `src/core/nim_compare.zig` + `compare.py`: same board
  corpus, both engines, exact move/capture/score comparison and a rough
  process-timing diagnostic.
- `src/js_smoke.nim`, `js_search_smoke.nim`: JS backend executes both rules
  and minimax, not only that they compile.

## Run locally

Requires Nim 2.4.2, Zig 0.17.0, Python 3 and Node.js:

```sh
nim c -r poc/nim/tests/test_rules.nim
nim c -d:release -r poc/nim/tests/test_search.nim

nim js -d:release --out:js_search_smoke.js poc/nim/src/js_search_smoke.nim
node js_search_smoke.js

zig build-exe -O ReleaseFast -femit-bin=./zig_compare src/core/nim_compare.zig
nim c -d:release --out:./nim_compare poc/nim/src/compare.nim
python3 poc/nim/compare.py ./zig_compare ./nim_compare
```

GitHub Actions runs all platform tests, JS execution and the fixed-depth
cross-language comparison. Check the CI report before treating parity as
proven.

## Deliberate differences and limits

- Zig uses Xoshiro-based PRNG initialization for Zobrist keys. Nim POC uses
  seeded SplitMix64 for independent deterministic keys; **hash values are not
  expected to equal Zig's**. Incremental hash invariants and semantic search
  outcomes are compared instead.
- Nim `Move` uses `int` square indices for simplicity, unlike Zig's compact
  fixed-width `extern struct`. The POC is not ABI compatible and needs
  memory/throughput measurements before a production port.
- The POC implements **fixed-depth search only**. Wall-clock-limited
  iterative deepening and cancellation are not ported.
- The smoke speed lines from `compare.py` include process startup and only
  run a small search corpus. They are **not an authoritative speed benchmark**.
  Compare warmed/repeated fixed-depth runs and peak memory before deciding.
- Game state, game history management, LLM integrations, TUI, WebSocket server,
  browser worker integration, WASM ABI and distribution are not migrated.
  JavaScript backend currently uses BigInt for 64-bit hash arithmetic, which
  could have significant performance costs in a real browser workload.
- The Zig engine itself has a known 256-move generation cap and a potential
  stale transposition score across different clock/repetition states.
  These behaviors are preserved for a meaningful POC comparison.

## Exit criteria before expanding the migration

1. Platform builds and Nim rules/search fixtures succeed.
2. Exact fixed-depth results agree with the Zig engine on all corpus positions.
3. Differential tests expand to Spanish king edge cases, deeper searches,
   generated legal positions and threefold repetition.
4. Benchmark warmed native and JS workloads at matched search depths and
   measure bundle size and peak memory.
5. Evaluate browser Web Worker/PWA integration, or Nim C-to-WASM if JS is slow.
6. Only then consider moving the CI/release pipeline or replacing Zig.
