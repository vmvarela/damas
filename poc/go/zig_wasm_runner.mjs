// Execute the same Zig engine code under WebAssembly as in native tests.
// The benchmark-only exported ABI lives in src/core/wasm_bench.zig.
// Usage: node poc/go/zig_wasm_runner.mjs zig_compare.wasm [--bench rounds]
import { readFileSync } from "node:fs";
import { performance } from "node:perf_hooks";

const file = process.argv[2];
if (!file) {
  console.error("usage: node zig_wasm_runner.mjs zig_compare.wasm [--bench rounds]");
  process.exit(2);
}
const binary = readFileSync(file);
const { instance } = await WebAssembly.instantiate(binary, {
  env: { dz_now_ms: () => performance.now() },
});
const wasm = instance.exports;
const names = [
  "opening-english", "opening-spanish", "forced-capture",
  "flying-king", "promotion", "stalemate", "draw-clock",
];

if (process.argv[3] === "--bench") {
  const rounds = Number(process.argv[4] ?? "30");
  if (!Number.isInteger(rounds) || rounds < 1 || rounds > 10000) {
    throw new Error("invalid benchmark rounds");
  }
  const started = performance.now();
  const total = wasm.db_bench(rounds);
  const engineMs = performance.now() - started;
  if (typeof total !== "bigint" || total <= 0n) {
    throw new Error("zig wasm bench failed");
  }
  console.log(`BENCH:${total}`);
  console.log(`INNER_MS:${engineMs.toFixed(6)}`);
} else {
  for (let i = 0; i < names.length; i++) {
    const packed = wasm.db_case(i);
    if (packed === 0n) throw new Error("Zig wasm case failed: " + names[i]);
    const from = Number((packed >> 56n) & 255n);
    const to = Number((packed >> 48n) & 255n);
    const captured = Number((packed >> 40n) & 255n);
    const score = Number(BigInt.asIntN(32, packed & 0xFFFF_FFFFn));
    const nodes = wasm.db_last_nodes();
    console.log(`${names[i]}:${from}:${to}:${captured}:${score}:${nodes}`);
  }
}
