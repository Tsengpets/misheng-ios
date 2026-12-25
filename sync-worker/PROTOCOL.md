# 觅声云端歌单同步协议（S12 · Cloudflare Worker + KV）

版本：`1.0.0`　运行时：Cloudflare Workers ESM（无第三方依赖）　本地自测：Node 22 + `mock-server.mjs`

本服务为觅声 iOS 客户端提供**歌单库双向同步**：多台设备以 LWW（Last-Write-Wins，按时间戳）+ 墓碑优先的规则合并，服务端只存一份全量状态（KV 单 key `state:v1`）。

---

## 1. 鉴权

- 除 `GET /health` 外，所有请求必须携带请求头：

  ```
  Authorization: Bearer <SYNC_TOKEN>
  ```

- Token 来源（**禁止硬编码进代码或仓库**）：
  - Cloudflare Worker：环境变量 secret `SYNC_TOKEN`（`wrangler secret put SYNC_TOKEN`）；
  - 本地 mock：`process.env.SYNC_TOKEN`，未设置时回退 `"dev-token"`（仅本地开发）。
- 缺失 / 错误 token → `401`，响应体 `{"error":"unauthorized"}`。

## 2. 状态模型（KV 单 key `state:v1`）

```json
{
  "revision": 3,
  "serverTime": "2026-12-26T10:00:00.000Z",
  "playlists": {
    "pl-a": {
      "id": "pl-a",
      "name": "我的歌单",
      "coverURL": "",
      "sourceURL": "",
      "updatedAt": 1735200000000,
      "tracks": [
        {
          "title": "烂情歌",
          "artists": "曾雪雅",
          "album": "17",
          "durationMs": 318000,
          "coverURL": "https://example.com/cover.jpg",
          "provider": "qq",
          "localId": "qq",
          "qqMid": "004DW7B34VM7BC",
          "key": "local:pl-a:1"
        }
      ]
    }
  },
  "tombstones": {
    "pl-old": 1735200000000
  }
}
```

- `revision`：服务端整数，每次**实际发生变更**后 +1；幂等重复上传不递增。
- `updatedAt` / `deletedAt`：毫秒时间戳（整数），由客户端生成，用于 LWW 比较。
- track 字段白名单：`title, artists, album, durationMs, coverURL, provider, localId, qqMid, key`；多余字段丢弃，`tracks` 非数组时按 `[]` 处理。

## 3. 接口

### 3.1 `GET /health`（免鉴权）

响应 `200`：

```json
{ "ok": true, "service": "misheng-sync", "version": "1.0.0", "time": "2026-12-26T10:00:00.000Z" }
```

### 3.2 `GET /v1/playlists`

查询参数：

- `since=<revision>`（可选）：若服务端 `revision <= since`，返回 `{"unchanged":true,"revision":<n>,"serverTime":<iso>}` 以省流量；否则返回全量快照。

全量快照响应 `200`：

```json
{
  "revision": 3,
  "serverTime": "2026-12-26T10:00:00.000Z",
  "playlists": [ { "id": "pl-a", "name": "...", "coverURL": "", "sourceURL": "", "updatedAt": 0, "tracks": [] } ],
  "tombstones": [ { "id": "pl-old", "deletedAt": 1735200000000 } ]
}
```

### 3.3 `PUT /v1/playlists`（别名：`POST /v1/sync`）

请求体：

```json
{
  "baseRevision": 3,
  "deviceId": "ios-uuid-lowercase",
  "playlists": [ { "id": "pl-a", "name": "...", "coverURL": "", "sourceURL": "", "updatedAt": 1735200000000, "tracks": [] } ],
  "tombstones": [ { "id": "pl-old", "deletedAt": 1735200000000 } ]
}
```

- `playlists` / `tombstones` 均可省略（省略视为 `[]`）。
- 响应 `200`：合并后的全量快照，附加 `merged: true` 与 `appliedRevision`。

### 3.4 `DELETE /v1/playlists/:id`

请求体可选：`{ "deletedAt": 1735200000000 }`（省略用服务端当前时间）。写入墓碑并移除该歌单，返回快照 + `appliedRevision`。

### 3.5 状态码

| 状态码 | 含义 |
| --- | --- |
| 200 | 成功 |
| 400 | JSON 解析失败 / `playlists` 或 `tombstones` 非数组 / 单条缺 `id` 或 `name` |
| 401 | 未鉴权 |
| 405 | 路径存在但方法不支持 |
| 413 | 请求体超过 2MB |
| 500 | 服务端未捕获错误（JSON：`{"error":"internal error", ...}`） |
| 404 | 未知路径 |

## 4. 合并规则（LWW + 墓碑优先）

1. **先处理传入墓碑**：`tombstones[id] = max(旧值, deletedAt)`。
2. **墓碑清除旧歌单**：服务端现存且 `updatedAt <= tombstone.deletedAt` 的歌单移除。
3. **再处理传入歌单**：
   - 服务端存在该 id 墓碑：
     - `playlist.updatedAt <= tombstone.deletedAt` → 墓碑胜出，保留删除；
     - `playlist.updatedAt >  tombstone.deletedAt` → 视为删除后重建，移除墓碑并保留歌单。
   - 无墓碑：存在则取 `updatedAt` 较大者；相等时以服务端为准（幂等）；不存在则写入。
4. **服务端独有条目保留**：本次请求未携带、且无墓碑的歌单不会被删除（防止一台设备覆盖另一台数据）。
5. 发生实际变更时 `revision += 1`。

伪代码：

```text
merge(state, incoming):
    changed = false
    for t in incoming.tombstones:
        if t.deletedAt > state.tombstones[t.id]:
            state.tombstones[t.id] = t.deletedAt
            changed = true
    for id, p in state.playlists:
        if state.tombstones[id] exists and p.updatedAt <= state.tombstones[id]:
            delete state.playlists[id]
            changed = true
    for p in incoming.playlists:
        tomb = state.tombstones[p.id]
        if tomb exists:
            if p.updatedAt <= tomb: continue          # 墓碑胜出
            else: delete state.tombstones[p.id]       # 重建
        existing = state.playlists[p.id]
        if not existing: state.playlists[p.id] = p; changed = true
        else if p.updatedAt > existing.updatedAt:
            state.playlists[p.id] = p; changed = true
        # 相等 / 更旧 → 服务端为准
    if changed: state.revision += 1
```

## 5. 示例 curl

```bash
# 健康检查（免鉴权）
curl -s https://<your-worker-domain>/health

# 拉取全量
curl -s -H "Authorization: Bearer $SYNC_TOKEN" \
  https://<your-worker-domain>/v1/playlists

# 增量判断：本地已同步到 revision 3
curl -s -H "Authorization: Bearer $SYNC_TOKEN" \
  "https://<your-worker-domain>/v1/playlists?since=3"

# 上传 / 合并
curl -s -X PUT -H "Authorization: Bearer $SYNC_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"deviceId":"ios-uuid","playlists":[{"id":"pl-a","name":"我的歌单","updatedAt":1735200000000,"tracks":[]}]}' \
  https://<your-worker-domain>/v1/playlists

# 删除歌单（写墓碑）
curl -s -X DELETE -H "Authorization: Bearer $SYNC_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"deletedAt":1735200000000}' \
  https://<your-worker-domain>/v1/playlists/pl-a
```

## 6. iOS 客户端接入建议

### 6.1 类型对齐

```swift
struct SyncConfig: Codable, Equatable, Sendable {
    var baseURL: String   // 去尾斜杠，如 https://<your-worker-domain>
    var token: String
    var deviceId: String  // 本机 UUID 小写
    var enabled: Bool
}

struct SyncTombstone: Codable, Equatable, Hashable, Sendable {
    let id: String
    let deletedAt: Double  // 毫秒
}

struct SyncPlaylistDoc: Codable, Sendable {
    let id: String
    var name: String
    var coverURL: String
    var sourceURL: String
    var updatedAt: Double  // 毫秒
    var tracks: [LocalPlaylistTrack]
}

struct SyncSnapshot: Codable, Sendable {
    var revision: Int
    var serverTime: String?
    var unchanged: Bool?
    var playlists: [SyncPlaylistDoc]
    var tombstones: [SyncTombstone]
}
```

### 6.2 推送 / 拉取流程

1. **GET** `/v1/playlists?since=<本地保存的 revision>`；
   - 返回 `unchanged == true`：无远端变更；
   - 否则拿到远端快照，用与服务端**同规则**的本地合并引擎校验合并（LWW + 墓碑优先）。
2. **PUT** `/v1/playlists`，body 带上本地全量歌单 + 本地墓碑（`baseRevision` 传上次同步到的 revision）；服务端返回合并后全量快照，整体替换本地库。
3. 本地删除歌单时先记墓碑（`deletedAt = 当前毫秒`），下次同步随 PUT 上传；不要直接删除远端条目而不传墓碑。
4. 离线时只操作本地；联网后走一次「GET → 本地 merge → PUT」即可收敛。

### 6.3 本地合并引擎要点（与第 4 节一致）

- 歌单 `updatedAt` 大者胜；相等保留既有；
- 墓碑 `deletedAt >= playlist.updatedAt` → 删除；`deletedAt < playlist.updatedAt` → 移除墓碑保留歌单；
- 墓碑时间戳取 `max`；远端独有条目保留。

### 6.4 安全注意

- 必须使用 **HTTPS**（Cloudflare Worker 默认 HTTPS）；不要在明文 HTTP 上携带 Bearer token。
- Token 只存客户端 Keychain / 本地配置，**不要写进源码、打包产物或日志**；泄露后在 Worker 侧轮换 secret。
- 请求体限制 2MB；单曲信息以协议字段为准，不接收服务端外的额外元数据。

## 7. 部署步骤（Cloudflare Workers）

前置：安装 Wrangler，登录 Cloudflare 账号。

```bash
cd sync-worker

# 1. 创建 KV namespace（把输出的 id 填到 wrangler.toml 的 [[kv_namespaces]]）
wrangler kv namespace create SYNC_KV

# 2. 设置鉴权 token（交互式输入，不写进文件）
wrangler secret put SYNC_TOKEN

# 3. 本地预览（可选）
wrangler dev

# 4. 部署
wrangler deploy
```

部署后：

- 健康检查 `GET https://<worker-domain>/health` 返回 `ok:true`；
- 用 `Authorization: Bearer <token>` 调 `/v1/playlists` 验证 401 / 200；
- 本地联调：`node sync-worker/mock-server.mjs --port 8788`（token 用 `SYNC_TOKEN` 环境变量或默认 `dev-token`）。

## 8. 自测

```bash
node sync-worker/selftest.mjs
```

覆盖：健康检查、401、初始空快照、新建/幂等/LWW 双向/墓碑删除/删除后重建/墓碑传播/未带条目保留/`since` unchanged/400 校验/413/405/500/DELETE 接口/多设备收敛/并发串行化/50 条批量/中文标题/空歌单/字段完整性/时间戳一致性；同时对 Worker 导入级调用与本地 HTTP mock 两套实现跑同一套断言。
