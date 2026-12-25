/**
 * 觅声同步后端本地 mock（Node 22）。
 *
 * 与 Cloudflare Worker 行为一致：直接复用 worker.js 的 fetch 入口与合并核心，
 * KV 用进程内 Map 模拟。用于本地自测与联调。
 *
 * 用法：
 *   node sync-worker/mock-server.mjs --port 8788
 *   SYNC_TOKEN=dev-token node sync-worker/mock-server.mjs
 */

import http from "node:http";
import { fetch as workerFetch } from "./worker.js";

/** 进程内内存 KV（get/put 签名对齐 Cloudflare KV） */
export function createMemoryKV() {
  const store = new Map();
  return {
    async get(key) {
      return store.has(key) ? store.get(key) : null;
    },
    async put(key, value) {
      store.set(key, String(value));
    },
    async delete(key) {
      store.delete(key);
    },
    _dump() {
      return Object.fromEntries(store);
    },
  };
}

function parsePort() {
  const args = process.argv.slice(2);
  const idx = args.indexOf("--port");
  if (idx >= 0 && args[idx + 1]) return Number(args[idx + 1]);
  if (process.env.PORT) return Number(process.env.PORT);
  return 8788;
}

/** 构造 env 注入 Worker */
export function createEnv(kv = createMemoryKV()) {
  return {
    SYNC_TOKEN: process.env.SYNC_TOKEN || "dev-token",
    SYNC_KV: kv,
  };
}

async function readNodeBody(req) {
  const chunks = [];
  for await (const c of req) chunks.push(c);
  return Buffer.concat(chunks);
}

export function createServer(env) {
  const server = http.createServer(async (req, res) => {
    try {
      const body = await readNodeBody(req);
      const headers = {};
      for (const [k, v] of Object.entries(req.headers)) {
        if (v != null) headers[k] = Array.isArray(v) ? v.join(", ") : String(v);
      }
      const request = new Request(`http://127.0.0.1${req.url}`, {
        method: req.method,
        headers,
        body: body.length > 0 ? body : undefined,
      });
      const response = await workerFetch(request, env);
      const outBody = await response.text();
      res.statusCode = response.status;
      response.headers.forEach((value, key) => res.setHeader(key, value));
      res.end(outBody);
    } catch (err) {
      res.statusCode = 500;
      res.setHeader("Content-Type", "application/json; charset=utf-8");
      res.end(JSON.stringify({ error: "internal error", detail: String(err && err.message || err) }));
    }
  });
  return server;
}

// 直接运行时启动监听
if (process.argv[1] && process.argv[1].endsWith("mock-server.mjs")) {
  const port = parsePort();
  const env = createEnv();
  const server = createServer(env);
  server.listen(port, "127.0.0.1", () => {
    console.log(`misheng-sync mock listening on http://127.0.0.1:${port} (token: ${env.SYNC_TOKEN === "dev-token" ? "dev-token" : "<set>"})`);
  });
  const shutdown = () => server.close(() => process.exit(0));
  process.on("SIGINT", shutdown);
  process.on("SIGTERM", shutdown);
}
