# S14 实时 API 核验报告

- 生成时间：2026-12-26 03:36:22 UTC+08:00
- 环境：env_id=vm（Linux, Python 3.12.11）
- 目标：《烂情歌》- 曾雪雅，album=17，durationMs=318000，qqMid=004DW7B34VM7BC
- 汇总：**PASS=7 FAIL=0 SKIP=0**，总耗时 57.0s

| # | 核验项 | 结果 | 证据摘要 |
|---|---|---|---|
| 1 | 网易云 cloudsearch 严格匹配 | PASS | 唯一匹配 id=404465074 艺人=曾雪雅 时长=318615ms 专辑=17；共 9 首同名被拒；HTTP 200，耗时 479ms |
| 2 | 网易云外链 404465074 | PASS | HTTP 200 type=audio/mpeg bytes=5098728 跟随重定向可读；耗时 50446ms |
| 3 | 网易云外链 1969565116 | PASS | 非音频（HTTP 200 type=text/html;charset=utf8 bytes=107191），符合预期不可播；耗时 689ms |
| 4 | QQ xunhuisi 直连 | PASS | title=烂情歌 singer=曾雪雅；Range GET HTTP 206 type=audio/mp4 bytes=1024，耗时 219ms；主接口耗时 1040ms |
| 5 | QQ cyapi 直连 | PASS | name=烂情歌 artists=曾雪雅 duration=318s album=17；Range GET HTTP 206 type=audio/mpeg bytes=1024，耗时 247ms；主接口耗时 3859ms |
| 6 | playlists.json 核对 | PASS | 歌单数=5 曲目总数=1072 带 qqMid=121（覆盖率 11.3%） migu=475 qq=596；《烂情歌-曾雪雅》条目 3 条，其中 qqMid=004DW7B34VM7BC 的 3 条，localId 全部为 qq=True<br>  - {'playlist': '换一颗红豆', 'artists': '曾雪雅', 'durationMs': 318000, 'provider': 'folium.musicdl.qq', 'localId': 'qq', 'qqMid': '004DW7B34VM7BC'}<br>  - {'playlist': '日推 2026-12-25', 'artists': '曾雪雅', 'durationMs': 318000, 'provider': 'folium.musicdl.qq', 'localId': 'qq', 'qqMid': '004DW7B34VM7BC'}<br>  - {'playlist': '日推汇总', 'artists': '曾雪雅', 'durationMs': 318000, 'provider': 'folium.musicdl.qq', 'localId': 'qq', 'qqMid': '004DW7B34VM7BC'} |
| 7 | Models.swift 字段映射 | PASS | qqMid 赋值=True providerId 按 qqMid 派生=True durationMs 赋值=True |

## 说明
- 网易云 cloudsearch 严格匹配规则与 TrackMatcher 对齐：标题标准化相等、艺人至少一个共同 token、时长差 ≤ max(5s, 3%)。
- cyapi apikey 不在本仓库硬编码，脚本运行时从 LocalBackend.swift 源码提取；提取失败则该项 SKIP。
- 网络接口实测于 vm 云主机；QQ 外链 vkey 有时效，重跑时 music_url 为当次返回值。
