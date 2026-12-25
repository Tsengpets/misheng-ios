/**
 * 觅声同步后端自测（S12）。
 *
 * 覆盖契约列出的全部场景，分别对两套实现跑同一套断言：
 *   A. 导入级：直接 import worker.js，用内存 mock KV 调用 worker.fetch(request, env)；
 *   B. HTTP 级：启动 mock-server.mjs（Node http）走真实网络栈 fetch。
 *
 * 运行：node sync-worker/selftest.mjs   退出码 0 表示全部通过。
 */

import worker, { emptyState, normalizeTrack, normalizePlaylist, mergeState } from "./worker.js";
import { createServer, createEnv, createMemoryKV } from "./mock-server.mjs";

const workerFetch = (request, env) => worker.fetch(request, env);

let pass = 0;
let fail = 0;
const failures = [];

function check(cond, msg) {
  if (cond) {
    pass++;
  } else {
    fail++;
    failures.push(msg);
    console.error(`  ✗ ${msg}`);
  }
}

const DEV_TOKEN = "dev-token";

/** 直接调用 Worker 入口的 adapter */
function makeWorkerAdapter() {
  const kv = createMemoryKV();
  const env = createEnv(kv);
  return {
    label: "worker(import)",
    async call(method, path, opts = {}) {
      const headers = {};
      if (opts.token !== null) headers["Authorization"] = `Bearer ${opts.token ?? DEV_TOKEN}`;
      let body;
      if (opts.raw !== undefined) body = opts.raw;
      else if (opts.body !== undefined) {
        body = JSON.stringify(opts.body);
        headers["Content-Type"] = "application/json";
      }
      const req = new Request(`http://worker.local${path}`, { method, headers, body });
      const res = await workerFetch(req, env);
      const text = await res.text();
      let json = null;
      try { json = text ? JSON.parse(text) : null; } catch { json = null; }
      return { status: res.status, json };
    },
    env,
    kv,
  };
}

/** 走本地 HTTP mock server 的 adapter */
async function makeHttpAdapter() {
  const kv = createMemoryKV();
  const env = createEnv(kv);
  const server = createServer(env);
  await new Promise((res) => server.listen(0, "127.0.0.1", res));
  const port = server.address().port;
  const base = `http://127.0.0.1:${port}`;
  return {
    label: `mock-http(${port})`,
    async call(method, path, opts = {}) {
      const headers = {};
      if (opts.token !== null) headers["Authorization"] = `Bearer ${opts.token ?? DEV_TOKEN}`;
      let body;
      if (opts.raw !== undefined) body = opts.raw;
      else if (opts.body !== undefined) {
        body = JSON.stringify(opts.body);
        headers["Content-Type"] = "application/json";
      }
      const res = await fetch(base + path, { method, headers, body });
      const text = await res.text();
      let json = null;
      try { json = text ? JSON.parse(text) : null; } catch { json = null; }
      return { status: res.status, json };
    },
    close: () => new Promise((res) => server.close(res)),
  };
}

function sampleTrack(over = {}) {
  return {
    title: "烂情歌",
    artists: "曾雪雅",
    album: "17",
    durationMs: 318000,
    coverURL: "https://example.com/cover.jpg",
    provider: "qq",
    localId: "qq",
    qqMid: "004DW7B34VM7BC",
    key: "local:pl-a:1",
    ...over,
  };
}

async function suite(adapter) {
  const call = adapter.call;

  // 1. 健康检查免鉴权
  let r = await call("GET", "/health");
  check(r.status === 200, "[health] GET /health 200");
  check(r.json && r.json.ok === true, "[health] ok=true");
  check(r.json && r.json.service === "misheng-sync", "[health] service 字段正确");
  check(r.json && r.json.version === "1.0.0", "[health] version 1.0.0");
  check(r.json && typeof r.json.time === "string" && r.json.time.length > 0, "[health] time 为 ISO 字符串");

  // 2. 无 token 访问业务接口 → 401
  r = await call("GET", "/v1/playlists", { token: null });
  check(r.status === 401, "[auth] 无 Authorization 401");
  check(r.json && r.json.error === "unauthorized", "[auth] 401 body=unauthorized");

  // 3. 错误 token → 401
  r = await call("GET", "/v1/playlists", { token: "wrong-token" });
  check(r.status === 401, "[auth] 错误 token 401");

  // 4. 初始空快照
  r = await call("GET", "/v1/playlists");
  check(r.status === 200, "[init] 初始 GET 200");
  check(r.json.revision === 0, "[init] 初始 revision=0");
  check(Array.isArray(r.json.playlists) && r.json.playlists.length === 0, "[init] 初始 playlists 为空");
  check(Array.isArray(r.json.tombstones) && r.json.tombstones.length === 0, "[init] 初始 tombstones 为空");

  // 5. PUT 新建歌单
  const plA = {
    id: "pl-a",
    name: "我的歌单",
    coverURL: "",
    sourceURL: "",
    updatedAt: 1000,
    tracks: [sampleTrack()],
  };
  r = await call("PUT", "/v1/playlists", { body: { playlists: [plA] } });
  check(r.status === 200, "[put] 新建 PUT 200");
  check(r.json.merged === true, "[put] merged=true");
  check(r.json.appliedRevision === 1, "[put] revision 递增到 1");
  check(r.json.playlists.length === 1, "[put] 快照含 1 条歌单");
  const backA = r.json.playlists[0];
  check(backA.id === "pl-a" && backA.name === "我的歌单", "[put] 歌单 id/name 保留");
  check(backA.updatedAt === 1000, "[put] updatedAt 毫秒时间戳保留");
  const t = backA.tracks[0];
  check(t.title === "烂情歌" && t.artists === "曾雪雅" && t.qqMid === "004DW7B34VM7BC", "[track] 曲目字段完整");
  for (const f of ["title", "artists", "album", "durationMs", "coverURL", "provider", "localId", "qqMid", "key"]) {
    check(f in t, `[track] 输出含字段 ${f}`);
  }
  check(t.durationMs === 318000, "[track] durationMs 为整数毫秒");

  // 6. since=当前 revision → unchanged
  r = await call("GET", "/v1/playlists?since=1");
  check(r.status === 200, "[since] unchanged 请求 200");
  check(r.json.unchanged === true, "[since] 返回 unchanged=true");
  check(r.json.revision === 1, "[since] 仍带 revision");
  check(typeof r.json.serverTime === "string", "[since] 仍带 serverTime");

  // 7. since=旧 revision → 全量快照
  r = await call("GET", "/v1/playlists?since=0");
  check(r.json.unchanged !== true && r.json.playlists.length === 1, "[since] 旧 since 返回全量");

  // 8. 幂等重复 PUT（同 updatedAt，服务端为准，revision 不变）
  r = await call("PUT", "/v1/playlists", { body: { playlists: [plA] } });
  check(r.status === 200 && r.json.appliedRevision === 1, "[lww] 幂等重复 PUT revision 不变");

  // 9. LWW：服务端更新（updatedAt 1000）比客户端旧版本（900）新 → 保留服务端
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [{ ...plA, name: "旧名覆盖", updatedAt: 900 }] },
  });
  check(r.status === 200, "[lww] 旧版本 PUT 200");
  const kept = r.json.playlists.find((p) => p.id === "pl-a");
  check(kept.name === "我的歌单" && kept.updatedAt === 1000, "[lww] 远端新覆盖本地旧，服务端胜出");

  // 10. 客户端更新（1200）比服务端（1000）新 → 采用客户端
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [{ ...plA, name: "新名", updatedAt: 1200 }] },
  });
  check(r.json.appliedRevision === 2, "[lww] 本地新覆盖远端旧，revision=2");
  const newer = r.json.playlists.find((p) => p.id === "pl-a");
  check(newer.name === "新名" && newer.updatedAt === 1200, "[lww] 新 updatedAt 生效");

  // 11. 空歌单 + 中文标题
  const plB = { id: "pl-b", name: "日推 2026-12-26", coverURL: "", sourceURL: "", updatedAt: 2000, tracks: [] };
  r = await call("PUT", "/v1/playlists", { body: { playlists: [plB] } });
  check(r.status === 200 && r.json.appliedRevision === 3, "[empty] 空歌单 PUT revision=3");
  const backB = r.json.playlists.find((p) => p.id === "pl-b");
  check(backB.name === "日推 2026-12-26", "[i18n] 中文标题保留");
  check(Array.isArray(backB.tracks) && backB.tracks.length === 0, "[empty] tracks 为空数组");

  // 12. tracks 非数组当 []
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [{ id: "pl-c", name: "怪字段", updatedAt: 2100, tracks: "not-an-array" }] },
  });
  check(r.status === 200, "[validate] tracks 非数组不报错");
  check(r.json.playlists.find((p) => p.id === "pl-c").tracks.length === 0, "[validate] tracks 非数组归一化为 []");

  // 13. 50 条批量
  const batch = [];
  for (let i = 0; i < 50; i++) {
    batch.push({ id: `batch-${i}`, name: `批量歌单 ${i}`, updatedAt: 3000 + i, tracks: [sampleTrack({ key: `batch:${i}` })] });
  }
  r = await call("PUT", "/v1/playlists", { body: { playlists: batch } });
  check(r.status === 200, "[batch] 50 条批量 PUT 200");
  check(r.json.playlists.length === 53, "[batch] 全量共 53 条（3 旧 + 50）");

  // 14. 未带条目保留：只回传 pl-a，其余仍在
  r = await call("PUT", "/v1/playlists", { body: { playlists: [{ ...plA, updatedAt: 1200 }] } });
  check(r.json.playlists.length === 53, "[preserve] 未在请求中的服务端条目保留");

  // 15. 非法 JSON → 400
  r = await call("PUT", "/v1/playlists", { raw: "{not-json" });
  check(r.status === 400, "[validate] 非法 JSON 400");

  // 16. playlists 非数组 → 400
  r = await call("PUT", "/v1/playlists", { body: { playlists: "oops" } });
  check(r.status === 400, "[validate] playlists 非数组 400");

  // 17. 缺 id / 缺 name → 400
  r = await call("PUT", "/v1/playlists", { body: { playlists: [{ name: "缺 id", updatedAt: 1 }] } });
  check(r.status === 400, "[validate] 缺 id 400");
  r = await call("PUT", "/v1/playlists", { body: { playlists: [{ id: "no-name", updatedAt: 1 }] } });
  check(r.status === 400, "[validate] 缺 name 400");

  // 18. 大 body → 413
  const big = { id: "big", name: "x".repeat(2_100_000), updatedAt: 4000, tracks: [] };
  r = await call("PUT", "/v1/playlists", { body: { playlists: [big] } });
  check(r.status === 413, "[size] 超过 2MB 请求体 413");

  // 19. 方法不支持 → 405
  r = await call("POST", "/v1/playlists", { body: {} });
  check(r.status === 405, "[method] POST /v1/playlists 405");
  r = await call("GET", "/v1/playlists/pl-a");
  check(r.status === 405, "[method] GET 单歌单 405");

  // 20. DELETE 删除（带显式 deletedAt）
  const revBeforeDelete = (await call("GET", "/v1/playlists")).json.revision;
  r = await call("DELETE", "/v1/playlists/pl-a", { body: { deletedAt: 1000 } });
  check(r.status === 200, "[delete] DELETE 200");
  check(r.json.playlists.every((p) => p.id !== "pl-a"), "[delete] 快照中 pl-a 已移除");
  check(r.json.tombstones.some((t) => t.id === "pl-a" && t.deletedAt === 1000), "[delete] 墓碑写入");
  check(r.json.appliedRevision === revBeforeDelete + 1, "[delete] 删除后 revision 递增");

  // 21. 墓碑优先：旧 updatedAt(<=deletedAt) 不能复活
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [{ ...plA, updatedAt: 1000 }] },
  });
  check(r.json.playlists.every((p) => p.id !== "pl-a"), "[tomb] 旧歌单被墓碑压住不复活");
  check(r.json.tombstones.some((t) => t.id === "pl-a"), "[tomb] 墓碑传播保留");

  // 22. 删除后重建：updatedAt > deletedAt → 移除墓碑
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [{ ...plA, name: "重建", updatedAt: 2000 }] },
  });
  check(r.json.playlists.some((p) => p.id === "pl-a" && p.name === "重建"), "[tomb] 删除后重建成功");
  check(!r.json.tombstones.some((t) => t.id === "pl-a"), "[tomb] 重建后墓碑移除");

  // 23. 通过 PUT tombstones 删除
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [], tombstones: [{ id: "pl-a", deletedAt: 3000 }] },
  });
  check(r.json.tombstones.some((t) => t.id === "pl-a" && t.deletedAt === 3000), "[tomb] PUT 墓碑写入");
  check(r.json.playlists.every((p) => p.id !== "pl-a"), "[tomb] 对应歌单被移除");

  // 24. 墓碑取 max：更旧的 deletedAt 不回退
  r = await call("PUT", "/v1/playlists", {
    body: { tombstones: [{ id: "pl-a", deletedAt: 2000 }] },
  });
  check(r.json.tombstones.find((t) => t.id === "pl-a").deletedAt === 3000, "[tomb] 墓碑 deletedAt 取 max 不回退");

  // 25. 更新的 playlist 再次压过墓碑重建
  r = await call("PUT", "/v1/playlists", {
    body: { playlists: [{ ...plA, updatedAt: 4000 }] },
  });
  check(r.json.playlists.some((p) => p.id === "pl-a"), "[tomb] 新 playlist 再次重建");
  check(!r.json.tombstones.some((t) => t.id === "pl-a"), "[tomb] 墓碑再次清除");

  // 26. POST /v1/sync 别名
  r = await call("POST", "/v1/sync", { body: { playlists: [{ id: "pl-d", name: "别名歌单", updatedAt: 5000, tracks: [] }] } });
  check(r.status === 200 && r.json.merged === true, "[alias] POST /v1/sync 等价 PUT");
  check(r.json.playlists.some((p) => p.id === "pl-d"), "[alias] 别名写入成功");

  // 27. 多设备顺序同步收敛
  await call("PUT", "/v1/playlists", { body: { playlists: [{ id: "pl-e", name: "设备A", updatedAt: 6000, tracks: [] }] } });
  await call("PUT", "/v1/playlists", { body: { playlists: [{ id: "pl-e", name: "设备B旧", updatedAt: 5000, tracks: [] }] } });
  r = await call("PUT", "/v1/playlists", { body: { playlists: [{ id: "pl-e", name: "设备A再改", updatedAt: 7000, tracks: [] }] } });
  const e = r.json.playlists.find((p) => p.id === "pl-e");
  check(e.name === "设备A再改" && e.updatedAt === 7000, "[multi] 多设备顺序同步最终收敛到最新 LWW");

  // 28. 并发 PUT 串行化（单线程 mock）：5 个并行新增，最终数量与 revision 一致
  const before = (await call("GET", "/v1/playlists")).json;
  const results = await Promise.all(
    Array.from({ length: 5 }, (_, i) =>
      call("PUT", "/v1/playlists", { body: { playlists: [{ id: `par-${i}`, name: `并发 ${i}`, updatedAt: 8000 + i, tracks: [] }] } })
    )
  );
  check(results.every((x) => x.status === 200), "[concurrent] 并发 PUT 全部 200");
  r = await call("GET", "/v1/playlists");
  check(r.json.playlists.length === before.playlists.length + 5, "[concurrent] 并发后条目数正确");
  check(r.json.revision === before.revision + 5, "[concurrent] revision 按变更数递增");

  // 29. 时间戳一致性：回传 updatedAt 与发送一致
  const last = r.json.playlists.find((p) => p.id === "par-4");
  check(last.updatedAt === 8004, "[time] 毫秒时间戳一致");

  // 30. 内部合并核心纯函数校验
  const st = emptyState();
  mergeState(st, { playlists: [{ id: "x", name: "X", updatedAt: 10, tracks: [] }], tombstones: [] });
  check(st.playlists.x.updatedAt === 10, "[core] mergeState 纯函数写入");
  mergeState(st, { playlists: [], tombstones: [{ id: "x", deletedAt: 20 }] });
  check(st.tombstones.x === 20 && !st.playlists.x, "[core] mergeState 墓碑优先");
  check(typeof normalizeTrack({}).durationMs === "number", "[core] normalizeTrack 输出规整");
  check(normalizePlaylist({ id: "", name: "n" }) === null, "[core] normalizePlaylist 缺 id 返回 null");
}

async function main() {
  console.log("== 觅声同步后端 selftest ==");

  // A. Worker 导入级
  const workerAdapter = makeWorkerAdapter();
  console.log(`\n-- 套件: ${workerAdapter.label}`);
  await suite(workerAdapter);

  // Worker 500 兜底：KV 抛错时返回 500 JSON
  const badKv = { async get() { throw new Error("kv down"); }, async put() { throw new Error("kv down"); } };
  const badEnv = createEnv(badKv);
  const req = new Request("http://worker.local/v1/playlists", {
    method: "GET",
    headers: { Authorization: `Bearer ${DEV_TOKEN}` },
  });
  const res = await workerFetch(req, badEnv);
  const body = await res.json();
  check(res.status === 500 && body.error === "internal error", "[500] 未捕获错误返回 500 JSON");

  // B. HTTP mock 全量
  const httpAdapter = await makeHttpAdapter();
  console.log(`\n-- 套件: ${httpAdapter.label}`);
  try {
    await suite(httpAdapter);
  } finally {
    await httpAdapter.close();
  }

  console.log(`\n== 结果: PASS=${pass} FAIL=${fail} 断言总数=${pass + fail} ==`);
  if (fail > 0) {
    console.error("失败项:");
    for (const f of failures) console.error(` - ${f}`);
    process.exit(1);
  }
  process.exit(0);
}

main().catch((err) => {
  console.error("selftest 异常:", err);
  process.exit(1);
});
