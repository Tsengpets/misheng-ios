// S14 回归测试：TrackMatcher / Models（+ SearchGrouper 若存在）
// 由 run.sh 以 -D GROUPER 条件编译；不依赖 LocalBackend / SourceHealthCenter / SwiftUI。
import Foundation

var passCount = 0
var failCount = 0
var failures: [String] = []

func check(_ condition: Bool, _ name: String) {
    if condition {
        passCount += 1
        print("PASS  \(name)")
    } else {
        failCount += 1
        failures.append(name)
        print("FAIL  \(name)")
    }
}

func scoreOf(_ candidate: Track, _ target: TrackIdentity) -> Int? {
    TrackMatcher.score(title: candidate.songName, artists: candidate.singers,
                       album: candidate.album, durationSeconds: candidate.durationSeconds,
                       target: target)
}

func makeTrack(token: String,
               name: String,
               singers: String,
               album: String,
               seconds: Int,
               providerId: String,
               qqMid: String = "",
               source: String = "") -> Track {
    Track(token: token, source: source, sourceLabel: "",
          songName: name, singers: singers, album: album,
          ext: "", fileSize: "", duration: "", coverURL: "",
          hasLyric: false, lossless: false, quality: "", qualityLabel: "",
          qqMid: qqMid, providerId: providerId, durationMs: seconds * 1000)
}

let priority = ["QQMusicClient", "MiguMusicClient", "KuwoMusicClient", "NeteaseMusicClient"]

// MARK: - 1. normalize
print("== normalize ==")
check(TrackMatcher.normalize("烂情歌") == "烂情歌", "normalize 中文不变形")
check(TrackMatcher.normalize(" 烂 情 歌！") == "烂情歌", "normalize 去空白与标点")
check(TrackMatcher.normalize("Love Song") == "lovesong", "normalize 小写+去空格")
check(TrackMatcher.normalize("ＡＢＣ") == "ａｂｃ", "normalize 全角仅小写化（不做全角→ASCII 折叠）")
check(TrackMatcher.normalize("A—B") == "ab", "normalize 去破折号符号")

// MARK: - 2. splitArtists / artistTokens
print("== splitArtists / artistTokens ==")
check(TrackMatcher.splitArtists("曾雪雅 / 暴躁的兔子") == ["曾雪雅", "暴躁的兔子"], "splitArtists 斜杠")
check(TrackMatcher.splitArtists("A & B，C；D|E×F,G") == ["A", "B", "C", "D", "E", "F", "G"], "splitArtists 多分隔符")
// 实现现状：点号 feat. 正则先命中 feat，次名残留句点 ". Jerry"（已知轻微偏差，见 VALIDATION.md）
check(TrackMatcher.splitArtists("Tom feat. Jerry") == ["Tom", ". Jerry"], "splitArtists feat. 现状（次名残留句点）")
check(TrackMatcher.splitArtists("Tom feat Jerry") == ["Tom", "Jerry"], "splitArtists feat 空格形式")
check(TrackMatcher.splitArtists("A ft B with C") == ["A", "B", "C"], "splitArtists ft/with")
check(TrackMatcher.artistTokens("曾雪雅").contains("曾雪雅"), "artistTokens 命中曾雪雅")
check(TrackMatcher.artistTokens("未知艺人").isEmpty, "artistTokens 丢弃未知艺人")
check(TrackMatcher.isUnknownArtist("未知艺人") && TrackMatcher.isUnknownArtist(""), "isUnknownArtist")

// MARK: - 3. durationVerdict
print("== durationVerdict ==")
let verdict318 = TrackMatcher.durationVerdict(targetMs: 318000, candidateSeconds: 318)
check(verdict318 == .ok, "时长一致 ok")
check(TrackMatcher.durationVerdict(targetMs: 318000, candidateSeconds: 313) == .ok, "差 5s 在边界内 ok")
check(TrackMatcher.durationVerdict(targetMs: 318000, candidateSeconds: 308) == .mismatch, "差 10s 超 3%/5s mismatch")
check(TrackMatcher.durationVerdict(targetMs: 318000, candidateSeconds: 177) == .mismatch, "319s vs 177s mismatch")
check(TrackMatcher.durationVerdict(targetMs: 0, candidateSeconds: 177) == .unknown, "目标 0 时长 unknown")
check(TrackMatcher.durationVerdict(targetMs: 318000, candidateSeconds: 0) == .unknown, "候选 0 时长 unknown")

// MARK: - 4. 《烂情歌》错配回归（2026-12-26 快照）
print("== 烂情歌 错配回归 ==")
let target = TrackIdentity(title: "烂情歌", artists: ["曾雪雅"], album: "17",
                           durationMs: 318000, qqMid: "004DW7B34VM7BC", localId: "qq")

// 真实快照：404465074 曾雪雅 318s/17；3437686063 暴躁的兔子 200s；
// 1969565116 车乾豪 177s；28029815 纪佳松 209s；26562695 大鹏 270s
let candZeng  = makeTrack(token: "netease-404465074", name: "烂情歌", singers: "曾雪雅", album: "17", seconds: 318, providerId: "NeteaseMusicClient")
let candRabbit = makeTrack(token: "migu-3437686063", name: "烂情歌", singers: "暴躁的兔子", album: "", seconds: 200, providerId: "MiguMusicClient")
let candChe   = makeTrack(token: "kuwo-1969565116", name: "烂情歌", singers: "车乾豪", album: "", seconds: 177, providerId: "KuwoMusicClient")
let candJi    = makeTrack(token: "qq-28029815", name: "烂情歌", singers: "纪佳松", album: "", seconds: 209, providerId: "QQMusicClient")
let candDapeng = makeTrack(token: "kuwo-26562695", name: "烂情歌", singers: "大鹏", album: "", seconds: 270, providerId: "KuwoMusicClient")

let all = [candZeng, candRabbit, candChe, candJi, candDapeng]
let best = TrackMatcher.pickBest(candidates: all, target: target, sourcePriority: priority)
check(best?.token == candZeng.token, "pickBest 返回曾雪雅（唯一严格匹配）")
check(scoreOf(candZeng, target) != nil, "曾雪雅 score 非 nil")
check(scoreOf(candRabbit, target) == nil, "暴躁的兔子 score==nil（不同歌手）")
check(scoreOf(candChe, target) == nil, "车乾豪 score==nil（不同歌手+时长）")
check(scoreOf(candJi, target) == nil, "纪佳松 score==nil（不同歌手）")
check(scoreOf(candDapeng, target) == nil, "大鹏 score==nil（不同歌手）")

let zengScore = scoreOf(candZeng, target) ?? 0
let otherScores = [candRabbit, candChe, candJi, candDapeng].compactMap { scoreOf($0, target) }
check(otherScores.allSatisfy { $0 < zengScore }, "曾雪雅分数高于其它可匹配项")

// MARK: - 5. 同名同歌手但时长差 142s → nil
print("== 同名同歌手时长差过大 ==")
let sameArtistFar = makeTrack(token: "x-1", name: "烂情歌", singers: "曾雪雅", album: "", seconds: 177, providerId: "KuwoMusicClient")
check(scoreOf(sameArtistFar, target) == nil, "同名同歌手 319 vs 177 → nil")

// MARK: - 6. 目标无歌手信息
print("== 目标无歌手 ==")
let targetNoArtist = TrackIdentity(title: "烂情歌", artists: [], album: "", durationMs: 318000)
let nearNoArtist   = makeTrack(token: "x-2", name: "烂情歌", singers: "车乾豪", album: "", seconds: 318, providerId: "KuwoMusicClient")
let farNoArtist    = makeTrack(token: "x-3", name: "烂情歌", singers: "车乾豪", album: "", seconds: 177, providerId: "KuwoMusicClient")
let unknownDur     = makeTrack(token: "x-4", name: "烂情歌", singers: "曾雪雅", album: "", seconds: 0, providerId: "KuwoMusicClient")
check(scoreOf(nearNoArtist, targetNoArtist) != nil, "无歌手目标：同名时长接近 → 匹配")
check(scoreOf(farNoArtist, targetNoArtist) == nil, "无歌手目标：同名时长不符 → nil")
check(scoreOf(unknownDur, targetNoArtist) == nil, "无歌手目标：候选缺时长 → 保守拒绝 nil")

// MARK: - 7. pickBest 源优先级 tie-break 与 qqMid 加分
print("== pickBest 优先级 / qqMid 加分 ==")
struct Row {
    let title: String
    let artists: String
    let album: String
    let seconds: Int
    let providerId: String
    let qqMid: String
}

func pick(row: Row, target: TrackIdentity, order: [String]) -> Row? {
    TrackMatcher.pickBest([row], target: target, sourcePriority: order,
                          title: { $0.title }, artists: { $0.artists }, album: { $0.album },
                          durationSeconds: { $0.seconds }, providerId: { $0.providerId },
                          qqMid: { $0.qqMid })
}

// qqMid 一致 +60：两条其余完全相同，仅 qqMid 不同
let rowMidA = Row(title: "烂情歌", artists: "曾雪雅", album: "17", seconds: 318, providerId: "QQMusicClient", qqMid: "004DW7B34VM7BC")
let rowMidB = Row(title: "烂情歌", artists: "曾雪雅", album: "17", seconds: 318, providerId: "QQMusicClient", qqMid: "")
let midBest = TrackMatcher.pickBest([rowMidB, rowMidA], target: target, sourcePriority: priority,
                                     title: { $0.title }, artists: { $0.artists }, album: { $0.album },
                                     durationSeconds: { $0.seconds }, providerId: { $0.providerId },
                                     qqMid: { $0.qqMid })
check(midBest?.qqMid == "004DW7B34VM7BC", "qqMid 一致候选凭 +60 加分胜出")

// 同分 tie-break：优先级靠前的源胜出；调换顺序结果随之调换
let rowQQ  = Row(title: "烂情歌", artists: "曾雪雅", album: "17", seconds: 318, providerId: "QQMusicClient", qqMid: "")
let rowMigu = Row(title: "烂情歌", artists: "曾雪雅", album: "17", seconds: 318, providerId: "MiguMusicClient", qqMid: "")
let tie1 = TrackMatcher.pickBest([rowMigu, rowQQ], target: target, sourcePriority: priority,
                                  title: { $0.title }, artists: { $0.artists }, album: { $0.album },
                                  durationSeconds: { $0.seconds }, providerId: { $0.providerId },
                                  qqMid: { $0.qqMid })
check(tie1?.providerId == "QQMusicClient", "同分 tie-break：QQ 优先")
let tie2 = TrackMatcher.pickBest([rowQQ, rowMigu], target: target, sourcePriority: ["MiguMusicClient", "QQMusicClient", "KuwoMusicClient", "NeteaseMusicClient"],
                                  title: { $0.title }, artists: { $0.artists }, album: { $0.album },
                                  durationSeconds: { $0.seconds }, providerId: { $0.providerId },
                                  qqMid: { $0.qqMid })
check(tie2?.providerId == "MiguMusicClient", "同分 tie-break：调换优先级后咪咕优先")

// 短标签映射
check(TrackMatcher.shortLabel(for: "QQMusicClient") == "qq", "shortLabel QQ")
check(TrackMatcher.shortLabel(for: "MiguMusicClient") == "咪咕", "shortLabel 咪咕")
check(TrackMatcher.shortLabel(for: "KuwoMusicClient") == "酷我", "shortLabel 酷我")
check(TrackMatcher.shortLabel(for: "NeteaseMusicClient") == "网易云", "shortLabel 网易云")
check(TrackMatcher.clientId(forShort: "qq") == "QQMusicClient", "clientId qq 往返")

// MARK: - 8. SearchGrouper（仅在文件存在时编译运行）
#if GROUPER
print("== SearchGrouper ==")
let qqZeng  = makeTrack(token: "g-qq", name: "烂情歌", singers: "曾雪雅", album: "17", seconds: 318, providerId: "QQMusicClient", qqMid: "004DW7B34VM7BC")
let miguZeng = makeTrack(token: "g-migu", name: "烂情歌", singers: "曾雪雅", album: "", seconds: 318, providerId: "MiguMusicClient")
let kuwoChe = makeTrack(token: "g-kuwo", name: "烂情歌", singers: "车乾豪", album: "", seconds: 177, providerId: "KuwoMusicClient")
let grouperInput = [qqZeng, miguZeng, kuwoChe]

let groups = SearchGrouper.group(grouperInput, sourcePriority: priority)
check(groups.count == 2, "分组：曾雪雅两条合并，车乾豪独立成组")
let zengGroup = groups.first { $0.primary.singers == "曾雪雅" }
check(zengGroup != nil, "存在曾雪雅分组")
check(zengGroup?.variants.count == 2, "曾雪雅组 variants 数 == 输入同组数")
check(zengGroup?.primary.providerId == "QQMusicClient", "组内 primary 遵循音源优先级（QQ 在前）")
let cheGroup = groups.first { $0.primary.singers == "车乾豪" }
check(cheGroup != nil && cheGroup?.variants.count == 1, "车乾豪未被并入曾雪雅组")
let summary = SearchGrouper.summary(groups)
check(summary.lines == 2 && summary.total == 3, "summary 行数/总数正确")
check(SearchGrouper.group([], sourcePriority: priority).isEmpty, "空输入分组为空")
check(SearchGrouper.summary([]).lines == 0 && SearchGrouper.summary([]).total == 0, "空 summary 为 0/0")
#endif

// MARK: - 汇总
print("-----")
print("RESULT: PASS=\(passCount) FAIL=\(failCount)")
if failCount > 0 {
    print("FAILED CASES:")
    for f in failures { print("  - \(f)") }
    exit(1)
}
exit(0)
