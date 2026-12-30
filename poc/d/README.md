# D fixed-depth core POC

Standalone rules and engine, with the same scope as the other POCs: English/Spanish
draughts, fixed-depth alpha-beta, deterministic Zobrist hashing, transposition
table, repetition and draw clock. No third-party D packages.

Install [LDC 1.43.0](https://github.com/ldc-developers/ldc/releases/tag/v1.43.0).
From this directory (use `damas.exe` on Windows):

```sh
ldc2 -unittest -O3 -boundscheck=on -of=tests rules.d search.d main.d core_test.d
./tests
ldc2 -O3 -release -boundscheck=on -of=damas rules.d search.d main.d
./damas
./damas --bench 30
```

The eleven `unittest` blocks include legal moves, incremental hashes, exact
evaluation, repetition and the common seven-case golden corpus. The released
benchmark takes 30 rounds of three identical positions (107,190 nodes).

The rules and recursive search are compiler-checked `@safe pure nothrow @nogc`.
The public search boundary allocates a fresh GC-managed table; fixed arrays and
immutable compile-time geometry/keys avoid per-node GC allocations. Phobos provides
`Nullable`, algorithms and I/O; no manual pointer arithmetic or trusted escape
hatches are introduced by this engine. Bounds checks remain on in the optimized
comparator. This is not a full production port.

See the [shared methodology and comparison](../blood/README.md).
