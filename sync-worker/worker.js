/**
 * 觅声 iOS 1.3 云端歌单双向同步后端（S12）
 *
 * Cloudflare Workers ESM 运行时实现：无第三方依赖，仅使用标准 fetch / Request / Response / Web Crypto 相关标准 API。
 * 状态保存在单个 KV key `state:v1`，绑定名 `SYNC_KV`；鉴权 token 来自 env.SYNC_TOKEN（wrangler secret）。
 *
 * 本文件同时被 Node 22 的 mock-server.mjs / selftest.mjs 直接 import：
 * 顶层不得使用任何 Node 专属 API，所有运行时对象都通过 fetch(request, env) 注入。
 */

export const STATE_KEY = "state:v1";
export const VERSION = "1.0.0";
export const MAX_BODY_BYTES = 2 * 1024 * 1024; // 2MB 请求体上限

/** 协议 track 字段白名单（只输出这些字段，未知字段丢弃） */
const TRACK_FIELDS = [
  "title",
  "artists",
  "album",
  "durationMs",
  "coverURL",
  "provider",
  "localId",
  "qqMid",
  "key",
];

function nowISO() {
  return new Date().toISOString();
}

function json(body, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...extraHeaders,
    },
  });
}

/** 空状态 */
export function emptyState() {
  return {
    revision: 0,
    serverTime: nowISO(),
    playlists: {},
    tombstones: {},
  };
}

/** 规范化单条 track；非字符串字段转字符串，durationMs 转整数 */
export function normalizeTrack(raw) {
  const src = raw && typeof raw === "object" ? raw : {};
  const out = {};
  for (const f of TRACK_FIELDS) {
    let v = src[f];
    if (f === "durationMs") {
      const n = Number(v);
      out[f] = Number.isFinite(n) && n > 0 ? Math.floor(n) : 0;
    } else {
      out[f] = v == null ? "" : String(v);
    }
  }
  return out;
}

/**
 * 规范化歌单。返回 null 表示校验不通过（缺 id / name）。
 * tracks 非数组时按 [] 处理。
 */
export function normalizePlaylist(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const id = raw.id == null ? "" : String(raw.id).trim();
  const name = raw.name == null ? "" : String(raw.name);
  if (!id || !name.trim()) return null;
  const tracks = Array.isArray(raw.tracks) ? raw.tracks.map(normalizeTrack) : [];
  return {
    id,
    name,
    coverURL: raw.coverURL == null ? "" : String(raw.coverURL),
    sourceURL: raw.sourceURL == null ? "" : String(raw.sourceURL),
    updatedAt: Math.floor(Number(raw.updatedAt) || 0),
    tracks,
  };
}

/** 从 KV 读取状态；损坏/缺失时回退空状态 */
export async function loadState(kv) {
  const raw = await kv.get(STATE_KEY);
  if (!raw) return emptyState();
  try {
    const s = JSON.parse(raw);
    return {
      revision: Number.isFinite(s.revision) ? Math.floor(s.revision) : 0,
      serverTime: typeof s.serverTime === "string" ? s.serverTime : nowISO(),
      playlists: s.playlists && typeof s.playlists === "object" ? s.playlists : {},
      tombstones: s.tombstones && typeof s.tombstones === "object" ? s.tombstones : {},
    };
  } catch {
    return emptyState();
  }
}

/** 写回 KV（单 key） */
export async function saveState(kv, state) {
  state.serverTime = nowISO();
  await kv.put(STATE_KEY, JSON.stringify(state));
}

/** 序列化为对外快照结构 */
export function toSnapshot(state) {
  return {
    revision: state.revision,
    serverTime: state.serverTime,
    playlists: Object.values(state.playlists).map((p) => ({ ...p, tracks: p.tracks.map((t) => ({ ...t })) })),
    tombstones: Object.entries(state.tombstones).map(([id, deletedAt]) => ({ id, deletedAt })),
  };
}

/**
 * 合并核心（LWW + 墓碑优先）。
 * 直接在 state 副本上修改；返回 { changed: boolean }。
 *
 * 规则（与 PROTOCOL.md / 客户端 SyncMergeEngine 一致）：
 *  1. 先处理传入 tombstones：tombstones[id] = max(旧, deletedAt)。
 *  2. 再处理传入 playlists：
 *     - 服务端存在该 id 的墓碑：
 *       * playlist.updatedAt <= tombstone.deletedAt → 墓碑胜出，删除该 playlist；
 *       * playlist.updatedAt  > tombstone.deletedAt → 视为删除后重建，移除墓碑并保留 playlist。
 *     - 服务端无墓碑：存在则取 updatedAt 较大者；相等时以服务端为准（幂等）；不存在则写入。
 *  3. 服务端已有、请求未带且无墓碑的条目：保留（避免覆盖丢数据）。
 */
export function mergeState(state, incoming) {
  let changed = false;
  const playlists = state.playlists;
  const tombstones = state.tombstones;

  const inTomb = Array.isArray(incoming.tombstones) ? incoming.tombstones : [];
  for (const t of inTomb) {
    if (!t || typeof t !== "object") continue;
    const id = t.id == null ? "" : String(t.id).trim();
    if (!id) continue;
    const deletedAt = Math.floor(Number(t.deletedAt) || 0);
    const prev = tombstones[id] || 0;
    if (deletedAt > prev) {
      tombstones[id] = deletedAt;
      changed = true;
    }
  }

  // 墓碑胜出：服务端现存且不新于墓碑的歌单一并移除
  for (const [id, tombAt] of Object.entries(tombstones)) {
    const existing = playlists[id];
    if (existing && existing.updatedAt <= tombAt) {
      delete playlists[id];
      changed = true;
    }
  }

  const inPlays = Array.isArray(incoming.playlists) ? incoming.playlists : [];
  for (const p of inPlays) {
    const existing = playlists[p.id];
    const tombAt = tombstones[p.id];

    if (tombAt != null) {
      if (p.updatedAt <= tombAt) {
        // 墓碑胜出
        if (existing) {
          delete playlists[p.id];
          changed = true;
        }
        continue;
      }
      // 删除后重建：移除墓碑
      delete tombstones[p.id];
      changed = true;
    }

    if (!existing) {
      playlists[p.id] = p;
      changed = true;
    } else if (p.updatedAt > existing.updatedAt) {
      playlists[p.id] = p;
      changed = true;
    }
    // 相等 → 服务端为准；更旧 → 保留服务端
  }

  return { changed };
}

/** 读取请求体；tooLarge / badJson 由调用方映射状态码 */
async function readBody(request) {
  const buf = await request.arrayBuffer();
  if (buf.byteLength > MAX_BODY_BYTES) return { tooLarge: true };
  if (buf.byteLength === 0) return { json: null };
  let jsonBody;
  try {
    jsonBody = JSON.parse(new TextDecoder().decode(buf));
  } catch {
    return { badJson: true };
  }
  return { json: jsonBody };
}

function isAuthorized(request, env) {
  const token = env && typeof env.SYNC_TOKEN === "string" ? env.SYNC_TOKEN : "";
  if (!token) return false; // 未配置 token 时拒绝（mock 默认 dev-token 由注入方提供）
  const auth = request.headers.get("authorization") || "";
  return auth === `Bearer ${token}`;
}

/** 写入串行化队列：避免并发请求读-改-写互相覆盖（单 isolate 内生效） */
let writeQueue = Promise.resolve();

/**
 * Worker fetch 入口。
 * @param {Request} request
 * @param {object} env { SYNC_TOKEN: string, SYNC_KV: { get(k):Promise<string|null>, put(k,v):Promise<void> } }
 */
export function fetch(request, env) {
  const method = request.method;
  const mutating = method === "PUT" || method === "POST" || method === "DELETE";
  if (!mutating) return handleRequest(request, env);
  // 串行化：前一个写请求完成后再处理下一个
  const next = writeQueue.then(() => handleRequest(request, env), () => handleRequest(request, env));
  writeQueue = next.catch(() => {});
  return next;
}

async function handleRequest(request, env) {
  try {
    const url = new URL(request.url);
    const path = url.pathname;

    // 健康检查：免鉴权
    if (path === "/health") {
      if (request.method !== "GET") return json({ error: "method not allowed" }, 405);
      return json({ ok: true, service: "misheng-sync", version: VERSION, time: nowISO() });
    }

    if (!isAuthorized(request, env)) {
      return json({ error: "unauthorized" }, 401);
    }

    const kv = env && env.SYNC_KV;
    if (!kv) return json({ error: "sync storage not configured" }, 500);

    // GET /v1/playlists
    if (path === "/v1/playlists" && request.method === "GET") {
      const state = await loadState(kv);
      const sinceRaw = url.searchParams.get("since");
      if (sinceRaw != null) {
        const since = Number(sinceRaw);
        if (Number.isFinite(since) && state.revision <= Math.floor(since)) {
          return json({ unchanged: true, revision: state.revision, serverTime: state.serverTime });
        }
      }
      return json(toSnapshot(state));
    }

    // PUT /v1/playlists 或 POST /v1/sync（别名）
    const isPut = path === "/v1/playlists" && request.method === "PUT";
    const isSyncAlias = path === "/v1/sync" && request.method === "POST";
    if (isPut || isSyncAlias) {
      const body = await readBody(request);
      if (body.tooLarge) return json({ error: "payload too large" }, 413);
      if (body.badJson) return json({ error: "bad request: invalid JSON" }, 400);
      const incoming = body.json;
      if (!incoming || typeof incoming !== "object" || Array.isArray(incoming)) {
        return json({ error: "bad request: body must be an object" }, 400);
      }
      if (incoming.playlists != null && !Array.isArray(incoming.playlists)) {
        return json({ error: "bad request: playlists must be an array" }, 400);
      }
      if (incoming.tombstones != null && !Array.isArray(incoming.tombstones)) {
        return json({ error: "bad request: tombstones must be an array" }, 400);
      }
      const normalized = [];
      for (const raw of Array.isArray(incoming.playlists) ? incoming.playlists : []) {
        const p = normalizePlaylist(raw);
        if (!p) return json({ error: "bad request: playlist missing id or name" }, 400);
        normalized.push(p);
      }
      const normTomb = Array.isArray(incoming.tombstones)
        ? incoming.tombstones
            .filter((t) => t && typeof t === "object" && t.id != null && String(t.id).trim())
            .map((t) => ({ id: String(t.id).trim(), deletedAt: Math.floor(Number(t.deletedAt) || 0) }))
        : [];

      const state = await loadState(kv);
      const { changed } = mergeState(state, { playlists: normalized, tombstones: normTomb });
      if (changed) state.revision += 1;
      await saveState(kv, state);
      const snap = toSnapshot(state);
      return json({ ...snap, merged: true, appliedRevision: state.revision });
    }

    // DELETE /v1/playlists/:id
    const delMatch = path.match(/^\/v1\/playlists\/([^/]+)\/?$/);
    if (delMatch && request.method === "DELETE") {
      const id = decodeURIComponent(delMatch[1]);
      let deletedAt = Date.now();
      const body = await readBody(request);
      if (!body.tooLarge && !body.badJson && body.json && typeof body.json === "object") {
        const d = Number(body.json.deletedAt);
        if (Number.isFinite(d) && d > 0) deletedAt = Math.floor(d);
      }
      const state = await loadState(kv);
      const prev = state.tombstones[id] || 0;
      let changed = false;
      if (deletedAt > prev) {
        state.tombstones[id] = deletedAt;
        changed = true;
      }
      if (state.playlists[id]) {
        delete state.playlists[id];
        changed = true;
      }
      if (changed) state.revision += 1;
      await saveState(kv, state);
      return json({ ...toSnapshot(state), merged: true, appliedRevision: state.revision });
    }

    // 已知路径方法错误 / 未知路径
    if (path.startsWith("/v1/")) {
      return json({ error: "method not allowed" }, 405);
    }
    return json({ error: "not found" }, 404);
  } catch (err) {
    const message = err && err.message ? String(err.message) : String(err);
    return json({ error: "internal error", detail: message }, 500);
  }
}

export default { fetch };
