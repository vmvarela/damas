# Go migration POC for damas

A companion experiment to [the Nim POC](../nim/README.md), **not a rewrite
of production Zig**. This branch is stacked on `poc/nim-core-port` so all
three implementations can be built and compared on the *same* CI runner.
Go 1.27.5 (latest official stable at the time of this POC) is pinned in CI;
the code deliberately uses only standard-library features available in Go 1.23+.

## Feature coverage

The code in `core/` covers the same fixed-depth scope as `poc/nim/src/`:

- 32-playable-square board, colors, pieces and ASCII representation.
- Fixed-size move list (256 max), complete capture chains and promotion.
- English and Spanish rules: mandatory captures, Spanish flying kings,
  quantity/quality laws and move legality.
- Deterministic SplitMix64 Zobrist table, incremental move hashing.
- Depth-preferred, direct-mapped transposition table.
- Zig-compatible material + positional evaluation (mobility, promotion,
  edge/perro penalty).
- Fixed-depth negamax alpha-beta, move ordering, repetition and 80-ply
  draw detection, stalemate handling and mate score normalization.
- No third-party Go dependencies.

**Not included:** game object, time-limited iterative deepening, GUI/TUI,
LLM, WebSocket server, release packaging, full browser worker integration.

## Run locally

```bash
cd poc/go
go test ./... -count=1
go test ./core -run '^$' -bench BenchmarkSearch -benchmem

# Golden position corpus
go run ./cmd/compare

# Repeated fixed-depth benchmark; prints BENCH:total_nodes
go run ./cmd/compare --bench 30

# Browser-oriented compile (requires a matching Go wasm_exec.js runtime)
GOOS=js GOARCH=wasm go build -o ../../go_compare.wasm ./cmd/compare
node "$(go env GOROOT)/lib/wasm/wasm_exec_node.js" ../../go_compare.wasm
```

## Same-runner Zig vs Nim vs Go performance and lines

The CI job `Three-language golden parity + measured throughput` compiles:
- Zig 0.17.0 with `ReleaseFast`;
- Nim 2.4.2 with `-d:release`;
- Go 1.27.5 using `go build`;
- Nim JavaScript backend and Go's `js/wasm` target under Node 24.

It verifies that **seven exact reference positions** agree on
from/to/captures/score, then performs **30 iterations in-process** over
identical depth-5 opening/king positions, **5 independent trials** and reports
the median nodes/second. Per-language nodes may differ slightly if move
ordering differs; nodes/s is reported independently, while the same positions
and depth are used. Short runtimes and process startup are still sources of
noise; this is a controlled comparison, not a laboratory benchmark.

`linecount.py` counts **nonblank, noncomment source-code lines** in core
and search modules only. It excludes unit tests, CLIs, benchmarking harness,
docs, CI, packaging and Zig's embedded `test` declarations.

The results are printed in CI logs and uploaded as
`go-poc-three-language-benchmark/benchmark-results.json`.

### Web tradeoff

Go's standard `js/wasm` output requires the Go JavaScript runtime;
Nim's JS backend emits JavaScript directly. Both can run under Node,
but this experiment **does not claim** that either integrates unchanged
with the existing `damas.wasm` ABI or PWA/Web Worker.

Expect Go's standard-library runtime to increase web bundle size compared
to the existing Zig WASM or Nim-generated JS; the CI measures raw and gzip
sizes so this cost is visible.

## Conditions before choosing a migration

1. All three native OS builds and Go tests pass.
2. All seven golden scenarios match Zig, Nim and Go (also on JS/wasm).
3. Confirm median speed and size with **repeated** depth-5 searches.
4. Expand generated-position differential tests and harder Spanish king
   edge cases before deciding that any implementation is equivalent.
5. Test a real browser Worker/PWA integration, not only a Node smoke.


## Zig WebAssembly baseline (follow-up)

The POC adds **two independent Zig WASM checks**:

1. `src/core/wasm_bench.zig` compiles the **unchanged Zig board/rules/
   minimax engine modules** to `wasm32-freestanding` with `ReleaseFast`.
   It exports benchmark-only helpers (seven fixed-depth golden cases and
   the same 3-position depth-5 repeated workload used by Go/Nim). The
   JavaScript runner `zig_wasm_runner.mjs` calls these directly.
   This means **Zig WASM, Go WASM, Nim JS** run the same algorithmic
   workload inside Node/V8; their node counts and results are also verified
   against native Zig. Results are saved in `benchmark-results.json`.
2. `zig build web -Doptimize=ReleaseSmall` produces the unchanged,
   **production `zig-out/web/damas.wasm`**, including game state, JSON
   protocol and engine. An isolated CI job starts Chrome and exercises the
   actual `apps/web/engine-worker.js`: initialize WASM, new game, legal
   move and real `compute_minimax` under a 20 ms budget. This is a
   **browser integration smoke**, not a controlled fixed-depth benchmark
   of the production ABI (which uses time-limited iterative deepening).

CI also reports raw/gzip bytes for **both** Zig WASM modules, Nim JS and
Go WASM. The production Zig WASM is a full-featured browser artifact,
while the engine-only benchmark binaries omit frontend/protocol glue, so
absolute file sizes are **not perfectly like-for-like**.

Go `wasm_exec.js`, the PWA HTML/CSS and packaging are excluded from
the engine-only size counts; production deployment comparisons need to
add their integration/runtime cost.

### Caveats

- The WASM benchmarks use Node/V8, while the production worker integration
  uses actual headless Chrome. Browser benchmark throughput can differ from
  Node; the real browser smoke validates feature integration, not speed.
- The Zig WASM benchmark uses `ReleaseFast` for throughput and the real
  Zig PWA uses `ReleaseSmall` for download size. Optimization mode is an
  explicit experimental variable.
- Fixed-depth engine benchmarks do not exercise JSON serialization, GUI
  rendering, time-limited iterative-deepening or WebSocket operations.
- All these changes are confined to the experiment; the original production
  modules and web assets remain unchanged.
