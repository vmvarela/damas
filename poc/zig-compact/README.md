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
python3 poc/blood/benchmark.py --languages zig compact d --output poc/zig-compact/results.json
```

All existing seven-language results stay in
[the original report](../blood/README.md). The compact benchmark uses a separate
file and a fresh same-host baseline. See the differential tests for the shared
scope and deterministic comparisons against the original.
