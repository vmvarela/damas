// Chromium smoke test using the REAL production Zig WASM protocol ABI,
// unchanged engine-worker.js and the full PWA's hosted assets.
// Requires an HTTP server started from the repo root, Playwright Core and
// Google Chrome (preinstalled on GitHub Actions Ubuntu runners).
import { chromium } from "playwright-core";

const origin = process.env.POC_ORIGIN || "http://127.0.0.1:8765";
const browser = await chromium.launch({
  channel: "chrome",
  headless: true,
  args: ["--no-sandbox", "--disable-dev-shm-usage"],
});
try {
  const page = await browser.newPage();
  const response = await page.goto(`${origin}/zig-out/web/index.html`, {
    waitUntil: "domcontentloaded",
    timeout: 30000,
  });
  if (!response?.ok()) throw new Error("PWA page is not served");

  const result = await Promise.race([
    page.evaluate(async () => {
    const worker = new Worker("/zig-out/web/engine-worker.js");
    const queue = [];
    let pending = null;

    worker.onmessage = ({ data }) => {
      if (pending) {
        const { resolve, reject } = pending;
        pending = null;
        data.type === "error" ? reject(new Error(data.message)) : resolve(data);
      } else {
        queue.push(data);
      }
    };
    worker.onerror = (e) => {
      if (pending) {
        pending.reject(new Error("worker exception: " + e.message));
        pending = null;
      }
    };

    const next = () => new Promise((resolve, reject) => {
      if (queue.length) {
        const item = queue.shift();
        item.type === "error" ? reject(new Error(item.message)) : resolve(item);
        return;
      }
      pending = { resolve, reject };
    });
    try {
      worker.postMessage({ type: "init", rules: "english" });
      const ready = await next();
      if (ready.type !== "ready") throw new Error("no WASM worker ready event");

      worker.postMessage({ type: "request", payload: { action: "new_game" } });
      const initial = await next();
      if (initial.type !== "response" || initial.msg.error || initial.msg.turn !== "white") {
        throw new Error("new_game response invalid: " + JSON.stringify(initial));
      }

      worker.postMessage({ type: "request", payload: {
        action: "make_move", from: 8, to: 12,
      } });
      const played = await next();
      if (played.type !== "response" || played.msg.error ||
          played.msg.turn !== "black") {
        throw new Error("make_move response invalid: " + JSON.stringify(played));
      }

      // Executes the REAL production iterative-deepening search in Chrome.
      worker.postMessage({ type: "request", payload: {
        action: "compute_minimax", time_limit_ms: 20,
      } });
      const engine = await next();
      if (engine.type !== "response" || engine.msg.error ||
          engine.msg.turn !== "white") {
        throw new Error("compute_minimax response invalid: " + JSON.stringify(engine));
      }
      return { initialTurn: initial.msg.turn,
               afterPlayer: played.msg.turn,
               afterEngine: engine.msg.turn,
               boardLength: engine.msg.board?.length };
    } finally {
      worker.terminate();
    }
    }),
    new Promise((_, reject) => setTimeout(() => reject(new Error("worker smoke timeout after 30s")), 30000)),
  ]);

  if (result.boardLength !== 64) {
    throw new Error("Zig PWA worker response board size != 64");
  }
  console.log("CHROMIUM ZIG PWA WORKER OK:", JSON.stringify(result));
} finally {
  await browser.close();
}
