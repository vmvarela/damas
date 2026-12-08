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
