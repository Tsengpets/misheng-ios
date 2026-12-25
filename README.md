# 觅声 for iOS（Misheng）

原生 SwiftUI 客户端，连接电脑上运行在 Folia 里的「觅声」后端（`/api`），把搜索结果、在线播放、同步歌词、队列切歌、音源开关和音质切换做成 iPhone 原生体验。

- 应用名：觅声
- Bundle ID：`top.izuna.misheng`
- 最低系统：iOS 17.0（iPhone）
- 版本：1.1.0 (4)
- 产物：**未签名 IPA**（`Misheng.ipa`），供 BariStore / LiveContainer 等自签工具签名安装

## 后端要求

- 电脑打开 Folia，自动拉起觅声后端（Python，默认端口 5000），`/api/status` 需包含 `api_version`（2）与 `server_version`。
- 觅声后端需要监听局域网，即 `app.py` 末尾 `MUSICDL_HOST` 默认为 `0.0.0.0`（可用环境变量覆盖）。
- iPhone 与电脑连接同一 Wi-Fi；App 设置页默认服务器地址为 `http://192.168.1.8:5000`，可改成电脑当前的局域网 IP 或本机域名 / Tunnel 的 HTTPS 地址。
- 电脑关机、休眠或手机离开同一 Wi-Fi 后无法播放。

## 功能范围（v1.1.0）

- 搜索：调用 `/api/search_job` 创建任务并每 350ms 轮询增量结果，兼容会缓冲 SSE 的 Wi-Fi 代理/路由器，同时保留每音源实时进度
- 歌单导入：首页右上角歌单按钮粘贴公开歌单链接（网易云 / QQ / 酷我 / 咪咕），调用 `/api/playlist` 解析；点歌单内任意歌曲时自动按歌名 + 歌手匹配音源并播放，上下首与自动下一首同样按需解析
- 音源开关：咪咕 / 网易云 / 酷我 / QQ（`/api/sources`）
- 播放：AVPlayer 直连 `/api/stream/<token>`，支持拖动进度、自动下一首、缓冲状态
- 后台播放：`UIBackgroundModes=audio`，锁屏 / 控制中心媒体控制（播放、暂停、上一首、下一首、进度）
- 歌词：`/api/lyric/<token>` LRC 解析，逐行高亮、点击歌词跳转
- 封面：`/api/cover/<token>`，同时写入锁屏封面
- 音质切换：`/api/quality`（标准 / 高品 / 无损，后端按音源能力实际返回）
- 设置：服务器地址保存与连接检测、使用说明
- 后端热更新自愈：启动 / 回到前台时比对 `/api/status` 的 `boot_id` 与 `server_version`；电脑端重启或更新后端、旧 token 失效时自动按歌名与歌手重新搜索，并从当前进度续播（最多重试 2 次）

未包含（依赖 Folia 桌面模组数据或登录态，不在本原生客户端范围）：下载管理、QQ 日推 / 扫码登录、本地曲库融合。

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
4. 电脑保持 Folia 运行，App 顶部状态点变为绿色「已连接」后即可搜索播放

## 目录结构

```
Misheng/
  Info.plist
  Assets.xcassets/            # AppIcon 由 CI 生成，AccentColor #FFB46B
  Sources/
    App.swift                 # @main
    Models.swift              # Track / SourceInfo / QualityResult / Playlist
    APIClient.swift           # REST + 搜索任务轮询 + 歌单解析
    PlayerStore.swift         # 搜索、播放、歌词、Now Playing、歌单导入
    Lyrics.swift              # LRC 解析
    Theme.swift               # Folia 暖色玻璃拟态样式
  Views/
    RootView.swift            # 首页：搜索、音源、结果列表
    TrackRow.swift
    MiniPlayerView.swift
    NowPlayingView.swift      # 封面、进度、控制、音质、歌词
    SettingsView.swift        # 服务器地址与说明
    PlaylistImportView.swift  # 歌单链接导入弹窗
scripts/make_icon.swift
project.yml                   # XcodeGen 工程定义
.github/workflows/ios.yml     # macOS 构建与发布
```

