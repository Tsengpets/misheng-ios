# S14 验收测试与验证 汇总报告

- 生成时间：2026-12-26 03:40 +08:00（Asia/Shanghai）
- 环境：env_id=`vm`（Linux x86_64）
- Swift 工具链：`/home/user/swift-toolchain/usr/bin/swiftc`（Swift 6.0.3, RELEASE, target x86_64-unknown-linux-gnu）
- Python：3.12.11（仅标准库）
- 范围：仅在 `repo/tests/**` 与 `repo/validation/**` 新建文件；未修改仓库其它文件；未执行 git push / gh / CI（仓库当前非 git 工作树）。

## 1. 交付文件（绝对路径）

| 文件 | 说明 |
|---|---|
| `/home/user/Doubao/chats/38462026525434626/repo/tests/matcher-tests/main.swift` | TrackMatcher / Models / SearchGrouper 回归断言主程序（Foundation-only，`-D GROUPER` 条件编译） |
| `/home/user/Doubao/chats/38462026525434626/repo/tests/matcher-tests/run.sh` | 编译 Models.swift + TrackMatcher.swift（+ 存在时 SearchGrouper.swift）并运行，结果写入 matcher-tests.log |
| `/home/user/Doubao/chats/38462026525434626/repo/tests/live-api-check.py` | 网易云 / QQ 实时接口核验 + playlists.json 核对，输出 live-api-report.md |
| `/home/user/Doubao/chats/38462026525434626/repo/tests/validate_swift_syntax.sh` | 逐文件 `swiftc -parse` 语法校验，输出 swift-parse.log |
| `/home/user/Doubao/chats/38462026525434626/repo/validation/matcher-tests.log` | 匹配回归测试真实输出 |
| `/home/user/Doubao/chats/38462026525434626/repo/validation/live-api-report.md` | 实时 API 核验明细 |
| `/home/user/Doubao/chats/38462026525434626/repo/validation/swift-parse.log` | Swift 语法逐文件结果 |
| `/home/user/Doubao/chats/38462026525434626/repo/validation/VALIDATION.md` | 本文件 |

## 2. 执行命令与真实输出摘要

### 2.1 匹配回归测试（matcher-tests）
命令：`bash tests/matcher-tests/run.sh`
- 编译：`swiftc -swift-version 5 -O -D GROUPER main.swift Models.swift TrackMatcher.swift SearchGrouper.swift`，编译成功 rc=0。
- 运行结果：**PASS=46 FAIL=0**，退出码 0，末尾 `RESULT: PASS=46 FAIL=0 / ALL PASS`。
- 覆盖断言：normalize（大小写/空白/标点/破折号/全角现状）；splitArtists/artistTokens（`/、,&，;；|+×`、feat/ft/with、未知艺人丢弃）；durationVerdict（≤5s 边界、3% 阈值、319 vs 177 mismatch、0 值 unknown）；《烂情歌》错配回归（404465074 曾雪雅 318s/17 唯一命中；暴躁的兔子/车乾豪/纪佳松/大鹏 score==nil，pickBest 返回曾雪雅）；同名同歌手时长差 142s → nil；无歌手目标三种分支；pickBest 源优先级 tie-break（双向调换）、qqMid 一致 +60 加分；shortLabel/clientId 往返；SearchGrouper 合并/不误合并/variants 数/primary 优先级/summary/空输入。
- SearchGrouper.swift 存在，已启用 GROUPER 分支；7 条分组断言全部 PASS。

### 2.2 实时 API 核验（live-api-check.py）
命令：`python3 tests/live-api-check.py`，退出码 0。
- **汇总：PASS=7 FAIL=0 SKIP=0**（明细见 live-api-report.md）。
- 网易云 cloudsearch：HTTP 200 / 479ms；严格筛选唯一匹配 id=404465074（曾雪雅 / 318615ms / 专辑 17），9 首同名（暴躁的兔子、车乾豪、纪佳松、大鹏、hue、Diablo808/Black Swag、陈旭侃、阿拉梅/小爱、李懋懋呀、吴海啸等）全部被拒。
- 网易云外链 404465074：跟随重定向 HTTP 200，`audio/mpeg`，5,098,728 字节，MPEG Layer III 128kbps 44.1kHz（file 复核为音频）；1969565116：HTTP 200 `text/html`（非音频，符合不可播预期，107,191 字节）。
- QQ xunhuisi（mid=004DW7B34VM7BC）：主接口 1,040ms，title=烂情歌、singer=曾雪雅；music_url Range `bytes=0-1023` → HTTP 206 `audio/mp4` 1024 字节（219ms）。
- QQ cyapi：主接口 3,859ms，name=烂情歌、artists=曾雪雅、duration=318s、album=17；url Range GET → HTTP 206 `audio/mpeg` 1024 字节（247ms）。apikey 运行时从 LocalBackend.swift 提取，未写入测试仓库。
- playlists.json（5 个歌单，1,072 首）：带 qqMid 121 首（覆盖率 11.3%），migu=475，qq=596；《烂情歌-曾雪雅》3 条（换一颗红豆 / 日推 2026-12-25 / 日推汇总），qqMid 均为 004DW7B34VM7BC，localId 均为 qq。
- Models.swift 映射核对：`qqMid = playlistItem.qqMid`、providerId 按 qqMid 派生、`durationMs = playlistItem.durationMs` 均存在。

### 2.3 Swift 语法校验（两轮）
命令：`bash tests/validate_swift_syntax.sh`
- 首轮（03:36，并行写入进行中）：**OK=36 FAIL=0 SKIP=0**。
- 等待 90 秒后 `ls` 复查契约清单 16 个 Swift 文件全部就位、部分文件（DownloadStore / QQDailyService / SourceRuleCenter）在首轮后仍有更新；最终轮（03:40）：**OK=36 FAIL=0 SKIP=0**，退出码 0。
- 覆盖：Misheng/Sources 21 个 .swift + Misheng/Views 15 个 .swift，逐个 `swiftc -parse -swift-version 5`。

## 3. 语法错误清单

**无。** 最终轮 36 个文件全部 OK，`swift-parse.log` 中无 FAIL 条目、无 error: 行。

## 4. 已知偏差 / 风险 / 未验证项

1. **TrackMatcher 轻微偏差（共享文件，S14 未改动）**：
   - 点号形式 `feat.` 正则先命中 `feat`，次名残留句点，split 结果为 `["Tom", ". Jerry"]`（空格形式 `feat` / `ft` / `with` 正常）。测试按实现现状断言并记录；建议 Organizer 后续收紧正则。
   - `normalize` 只做小写化 + 去空白/标点/符号，**不做全角→ASCII 折叠**（`ＡＢＣ` → `ａｂｃ`）；如后续需要全角折叠，需在 normalize 内补 NFKC 兼容分解。
   - 目标无歌手信息时，候选缺时长且歌手无法匹配 → 保守拒绝 nil（宁可不播，不播错），与契约“宁可提示失败”一致。
2. **Linux 编译覆盖范围**：`-parse` 只做语法解析；import Combine / AVFoundation / UIKit / SwiftUI / MediaPlayer / Network 的文件无法在 Linux 上 typecheck。已通过可执行二进制编译完成 typecheck 的仅 Models.swift + TrackMatcher.swift + SearchGrouper.swift（matcher-tests）；其余文件的类型正确性待 iOS 构建/Xcode 侧验证。
3. **真机与端到端未验证**：未在 iPhone 上安装运行；QQ 扫码登录、离线下载、云同步、本地文件导入等流程未在本环境实测（契约中由对应 owner 标注未真机验证项）。
4. **网络时效性**：QQ 外链 vkey / 网易云外链为当次返回，有时效；重跑时 music_url 会变化。live-api-check.py 在 vm 出口网络下通过；不同出口（尤其受限网络）结果可能不同。
5. **S12 sync-worker**：selftest.mjs / worker.js 已存在于仓库，但 S14 未运行其自测（属 S12 交付范围）。
6. 网易云外链 404465074 的 urllib 读取了完整 MP3（5.09MB），单次耗时约 50s；判定不受影响，后续如需提速可改为只读首字节。
