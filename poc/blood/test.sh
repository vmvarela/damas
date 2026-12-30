#!/bin/sh
# Run upstream POC tests unchanged plus Blood's native tests and finish gates.
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
zig test -O ReleaseFast src/core/engine_tests.zig
nim c -d:release --hints:off "--nimcache:$work/nim-rules" "--out:$work/nim-rules" -r poc/nim/tests/test_rules.nim
nim c -d:release --hints:off "--nimcache:$work/nim-search" "--out:$work/nim-search" -r poc/nim/tests/test_search.nim
(cd poc/go && go test ./... -count=1)
(cd poc/blood && blood test --all-reaching --release && blood check && blood lint)
(cd poc/rust && cargo test --release --locked --offline && cargo fmt --all -- --check && cargo clippy --release --locked --offline --all-targets -- -D warnings)
odin check poc/odin -vet
odin test poc/odin -o:speed -vet "-out:$work/odin-tests"

(cd poc/d && ldc2 -unittest -O3 -boundscheck=on "-of=$work/d-tests" rules.d search.d main.d core_test.d && "$work/d-tests")
