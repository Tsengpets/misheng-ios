# 觅声 for iOS（Misheng）

原生 SwiftUI 客户端，支持两种工作方式：

- **独立模式（本机直连，默认）**：App 内置 Python 觅声后端的等价 Swift 实现（`LocalBackend.swift`），直接请求 QQ / 咪咕 / 酷我 / 网易云公开接口，在本机解析流地址并通过内置代理播放，无需电脑常开。
- **远程模式**：连接电脑上运行在 Folia 里的「觅声」后端（`/api`），把搜索结果、在线播放、同步歌词、队列切歌、音源开关和音质切换做成 iPhone 原生体验。

- 应用名：觅声
- Bundle ID：`top.izuna.misheng`
- 最低系统：iOS 17.0（iPhone）
- 版本：1.3.0 (3)
- 产物：**未签名 IPA**（`Misheng.ipa`），供 BariStore / LiveContainer 等自签工具签名安装

## 功能范围（v1.3.0）

### 播放与匹配
- **严格匹配防错播（P0）**：`TrackMatcher` 统一做歌名/歌手/专辑/时长归一化与校验——歌名必须一致、艺人 token 必须有交集、时长差超过 max(5s, 3%) 直接拒绝；搜不到同名同歌手时宁可报错跳过，也不回退播放同名错配歌曲（修复《烂情歌》曾雪雅被错播为同名男声的问题）。
- **QQ songmid 直连**：歌单条目保留 `qqMid`（`songmid`），点播/预取时走 `/api/resolve_qq_mid` 等价直连（内置 xunhuisi / cyapi / hk0 链路 + 返回元数据歌名/歌手/时长校验），不再依赖慢且易错的关键词搜索。
- **本地播放管线**：内置本地代理（`LocalProxyServer`）转发流与封面/歌词；AVPlayer 后台播放、锁屏控制中心、逐行歌词、拖动进度、自动下一首预取。
- **离线/本地文件播放**：下载完成的曲目与导入的本地音频（`localfile-` token）直接以本地文件播放并读取离线歌词；音质切换在离线时给出提示。

### 搜索与音源
- **同名同歌手合并 + 行内切源**：搜索结果按「歌名 + 艺人」合并为一行（`SearchGrouper`），行内胶囊展示各音源变体并可直接切换播放。
- **音源健康与优先级**：记录每个音源的成功/失败次数、平均延迟、最近错误与状态（healthy / degraded / down / unknown，`SourceHealthCenter`）；支持上下调整优先级、启停音源（至少保留一个）、重置统计；搜索与解析回退均按优先级进行。

### 下载与离线缓存
- **整单/单曲下载**：`DownloadStore` 最多 2 并发，流式写入临时文件后原子入库，同步缓存 `.lrc` 歌词；支持暂停/继续/重试/删除/清空；索引 `index.json` 持久化，重启校验文件完整性。
- **下载管理页**：占用统计、当前列表一键下载、队列进度/暂停/失败原因、已下载列表（点击即离线播放）。
- **离线优先**：在线曲目若已下载则直接播放离线文件，断网可听。

### 歌单工具与持久化
- **歌单管理**（`PlaylistToolsView`）：新建歌单、保存当前列表为歌单、打开/重命名/删除、歌单体检与自动修复（空标题、重复项、空 key 等）、整单下载、展开曲目进行上移/下移/置顶/删除。
- **公开歌单导入为本地歌单**：独立模式下粘贴网易云 / QQ / 酷我 / 咪咕公开歌单链接，解析后写入本地歌单库并可直接打开。
- **本地歌单库**：`LocalPlaylistStorage` 持久化全部歌单与当前歌单。

### QQ 日推
- **QQ 扫码登录 + 手动 Cookie 兜底**：`QQDailyService` 走 QQ 扫码登录协议（xlogin → ptqrshow → ptqrlogin 轮询），也可直接粘贴 Cookie。
- **同步今日日推与归档**：拉取今日私享歌单写入「日推 YYYY-MM-DD」，并重建跨天去重的「日推汇总」；失败时保留旧数据并给出中文错误与重试入口。

### 音源接口热更新
- **规则包**（`SourceRuleCenter`）：可从 URL 导入 `schema: misheng.source.rules` 的 JSON 规则包，提供 QQ 解析模板（`{mid}` 占位）供 `LocalBackend` 优先使用；支持历史版本留档（最多 5 个）、回滚、恢复内置；规则包只接受解析模板，不内置任何密钥。

### 云端双向同步（可选）
- **Cloudflare Worker + KV 后端**（`sync-worker/`）：`Authorization: Bearer <token>` 鉴权，单 key 状态快照（`revision` / `serverTime` / `playlists` / `tombstones`），LWW + 墓碑删除合并、删除后重建处理、`since=` 增量 unchanged 分支、写请求串行化；附本地 Node mock、`selftest.mjs`（157 断言）与 `PROTOCOL.md`。
- **iOS 客户端**（`SyncStore` + `SyncView`）：配置服务器地址 / Token / 设备 ID，测试连接、立即同步；本地与远端按同一 LWW + 墓碑规则合并后应用全量快照；删除歌单时记录本地墓碑并随下次同步上传。

### 设置与其它
- 设置页集中入口：服务器地址与连接检测、音源健康与优先级、音源规则热更新、云端歌单双向同步。
- 远程模式保留：后端 `boot_id`/`server_version` 变化自动重新搜索续播、服务器地址保存与连接检测。
- 界面延续 Folia 暖色玻璃拟态风格（`Theme` / `glassCard` / `Pill`）。

## 后端要求（仅远程模式）

- 电脑打开 Folia，自动拉起觅声后端（Python，默认端口 5000），`/api/status` 需包含 `api_version`（2）与 `server_version`。
- 觅声后端需要监听局域网，即 `app.py` 末尾 `MUSICDL_HOST` 默认为 `0.0.0.0`（可用环境变量覆盖）。
- iPhone 与电脑连接同一 Wi-Fi；App 设置页可填电脑当前的局域网 IP 或 Tunnel 的 HTTPS 地址。

## 构建

GitHub Actions（macos-15 runner）自动构建，无需本地 Mac / Xcode：

1. `scripts/make_icon.swift` 用 CoreGraphics 生成 1024×1024 App 图标
2. `xcodegen generate` 生成 `Misheng.xcodeproj`
3. `xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO` 编译 Release 版 App
4. 打包 `Payload/Misheng.app` 为 `Misheng.ipa`（未签名）
5. 上传到 Release `ci-latest`：`Misheng.ipa` 与 `build-log.txt`

```bash
# 本地 Mac 上手动构建（可选）
brew install xcodegen
mkdir -p Misheng/Assets.xcassets/AppIcon.appiconset
swift scripts/make_icon.swift Misheng/Assets.xcassets/AppIcon.appiconset/AppIcon.png
xcodegen generate
xcodebuild -project Misheng.xcodeproj -scheme Misheng -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/Misheng.app Payload/
zip -qry Misheng.ipa Payload
```

## 安装（BariStore + LiveContainer）

`Misheng.ipa` 是未签名包，不能直接安装到非越狱设备，需要用已有的免费 Apple ID 证书签名：

1. 把 `Misheng.ipa` 传到 iPhone（文件 App / AirDrop / a-Shell 下载均可）
2. 在 BariStore / LiveContainer 中导入 IPA 并用已登录的 Apple ID 证书签名安装
3. 首次打开 App 时允许「本地网络」权限
4. 独立模式开箱即用；远程模式需电脑保持 Folia 运行，App 顶部状态点变为绿色「已连接」后即可搜索播放

## 云端同步后端部署（可选）

```bash
cd sync-worker
wrangler kv namespace create SYNC_KV     # 将返回的 id 填入 wrangler.toml
wrangler secret put SYNC_TOKEN           # 自定义一个足够长的随机 token
wrangler deploy
node selftest.mjs                        # 本地自测（Worker 导入 + HTTP mock）
node mock-server.mjs --port 8799         # 本地联调 mock
```

协议、合并规则与 curl 示例见 `sync-worker/PROTOCOL.md`。iOS 端在「设置 → 云端歌单双向同步」填入 Worker 地址（建议 HTTPS）与同一 Token。

## 目录结构

```
Misheng/
  Info.plist
  Assets.xcassets/            # AppIcon 由 CI 生成，AccentColor #FFB46B
  Sources/
    App.swift                 # @main，注入全部 EnvironmentObject
    Models.swift              # Track（含 qqMid/providerId/durationMs）/ SourceInfo / QualityResult / Playlist
    APIClient.swift           # 远程模式 REST + 搜索任务轮询 + 歌单解析
    LocalBackend.swift        # 独立模式后端：搜索/解析/直连 QQ/流代理/歌词/封面
    LocalProxyServer.swift    # 本机 HTTP 代理（AVPlayer 播放用）
    TrackMatcher.swift        # 严格匹配引擎（标题/艺人/时长/专辑）
    TrackResolver.swift       # 直连优先 + 严格搜索解析
    SearchGrouper.swift       # 同名同歌手合并 + 变体排序
    SourceHealth.swift        # 音源健康统计与优先级
    SourceRuleCenter.swift    # 音源解析规则热更新（规则包/历史/回滚）
    DownloadStore.swift       # 离线下载队列与索引
    LocalFileLibrary.swift    # 本地音频导入与曲库
    PlaylistLibrary.swift     # 本地歌单库与持久化
    PlaylistTools.swift       # 歌单工具逻辑（管理/体检/日推归档/公开歌单）
    QQDailyService.swift      # QQ 扫码登录、今日日推同步与归档
    SyncStore.swift           # 云端同步客户端（LWW + 墓碑）
    PlayerStore.swift         # 搜索、播放、歌词、Now Playing、离线/本地播放
    Lyrics.swift              # LRC 解析
    KuwoDES.swift / FoundationCompat.swift / Theme.swift
  Views/
    RootView.swift            # 首页：搜索、音源、合并结果行、更多菜单
    SearchResultRow.swift     # 合并行 + 行内切源胶囊
    TrackRow.swift / MiniPlayerView.swift / NowPlayingView.swift / FoliaStageView.swift
    DownloadsView.swift       # 下载管理
    PlaylistToolsView.swift   # 歌单管理
    PlaylistImportView.swift  # 歌单链接导入
    QQDailyView.swift         # QQ 日推 / 扫码登录
    LocalFilesView.swift      # 本地文件
    SourceHealthView.swift    # 音源健康与优先级
    SourceUpdateView.swift    # 音源规则热更新
    SyncView.swift            # 云端双向同步
    SettingsView.swift        # 服务器地址、工具入口与说明
sync-worker/                  # Cloudflare Worker + KV 同步后端、mock、selftest、PROTOCOL.md
tests/                        # 匹配引擎回归测试、实时 API 核验、Swift 语法校验脚本
validation/                   # 校验日志与报告
scripts/make_icon.swift
project.yml                   # XcodeGen 工程定义
.github/workflows/ios.yml     # macOS 构建与发布
```