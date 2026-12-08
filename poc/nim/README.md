# Nim POC (experimental)

This directory is an **additive feasibility experiment**, not an alternative
release, and does not change the production Zig engine or any packaging.

Nim version: **2.4.2**, no Nimble or third-party dependencies.

## Implemented

- `src/board.nim`: 32-square board, colors, pieces, coordinate conversion,
  opening position and the existing 64-byte ASCII representation.
- `src/moves.nim`: bounded move list, ordered captured squares, move equality.
- `src/rules.nim`: English and Spanish move generation, multi-captures,
  Spanish flying kings and quantity/quality selection, legality and promotion.
- `tests/test_rules.nim`: representative fixtures based on
  `src/core/board.zig`, `move.zig`, and `rules.zig`.
- `src/js_smoke.nim`: browser-backend compatibility smoke, run with Node.

## Run

```sh
nim c -r poc/nim/tests/test_rules.nim
nim js -d:release --out:js_smoke.js poc/nim/src/js_smoke.nim
node js_smoke.js
```

GitHub Actions runs the native tests on Linux/macOS/Windows and the JS
smoke on Linux. All CI checks are experimental until validated on the PR.

## Scope / limitations

The POC intentionally uses `int` for square indices and capture positions;
the original Zig move is a fixed-width `extern struct`. This is a semantic
prototype, **not an FFI/ABI replacement**.

No minimax, Zobrist/transposition table, game state, LLM integrations, TUI,
WebSocket, PWA, WASM binding or distribution is migrated. The browser smoke
proves only that the portable rules module compiles to JS; it does not prove
usable game-play speed or feature parity for the web app. Performance
and parity have **not** been benchmarked.

The Zig rules keep capture chain state by copying a 32-piece board per branch;
this first Nim port deliberately follows the same approach. The same 256-move
limit and post-generation Spanish capture-chain deduplication are kept,
including their original theoretical overflow limitation.

## Exit criteria before expanding the migration

1. All fixtures pass on the three native OS targets and the JS backend.
2. Run differential fixtures against Zig, including flying-king edge cases,
   promotion, quality law and legal move ordering.
3. Port a bounded minimax search and compare fixed-depth positions: legal
   moves, scores, nodes/s and peak memory in Zig vs Nim C and Nim JS.
4. Evaluate JS bundle size and Web Worker/PWA integration. If JS is too slow,
   evaluate the Nim-to-C-to-WASM toolchain before deciding.
5. Keep existing release pipelines unchanged until parity and portability
   are demonstrated.
