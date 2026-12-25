import Foundation

struct TrackResolveAttempt: Sendable {
    let source: String
    let success: Bool
    let latencyMs: Int
    let error: String?
}

struct TrackResolveOutcome: Sendable {
    let track: Track
    let usedDirectIdentity: Bool
    let attempts: [TrackResolveAttempt]
}

enum TrackResolveError: LocalizedError {
    case notFound(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notFound(let text): return text
        case .message(let text): return text
        }
    }
}

/// 统一的严格解析入口：
/// 1. 有 QQ songmid 时优先直连解析（不依赖关键词搜索，最快且不会错配）；
/// 2. 直连失败或没有身份信息时，按音源优先级并发关键词搜索，只用 TrackMatcher 严格匹配结果；
/// 3. 无严格匹配时抛错，由调用方提示用户，绝不回退到同名不同歌手的候选。
enum TrackResolver {
    static func resolveLocal(target: TrackIdentity, sourcePriority: [String], quality: String = "high") async throws -> TrackResolveOutcome {
        var attempts: [TrackResolveAttempt] = []
        let priority: [String] = sourcePriority.isEmpty ? SourceHealthCenter.shared.priorityOrder() : sourcePriority

        if !target.qqMid.isEmpty {
            let direct = LocalBackend.shared.registerQQTrack(qqMid: target.qqMid, title: target.title, artists: target.artistText, album: target.album, durationMs: target.durationMs, coverURL: target.coverURL)
            let started = Date()
            do {
                _ = try await LocalBackend.shared.resolveDirectOnly(token: direct.token, quality: quality)
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                attempts.append(TrackResolveAttempt(source: "QQMusicClient", success: true, latencyMs: ms, error: nil))
                SourceHealthCenter.shared.recordResolve(source: "QQMusicClient", success: true, latencyMs: ms, error: nil)
                return TrackResolveOutcome(track: direct, usedDirectIdentity: true, attempts: attempts)
            } catch {
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                let message = LocalBackend.message(for: error)
                attempts.append(TrackResolveAttempt(source: "QQMusicClient", success: false, latencyMs: ms, error: message))
                SourceHealthCenter.shared.recordResolve(source: "QQMusicClient", success: false, latencyMs: ms, error: message)
            }
        }

        let keyword = "\(target.title) \(target.artistText)".trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates: [Track] = []
        await withTaskGroup(of: (String, LocalSearchOutcome, Int).self) { group in
            for src in priority {
                group.addTask {
                    let started = Date()
                    let outcome = await LocalBackend.shared.search(client: src, keyword: keyword)
                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                    return (src, outcome, ms)
                }
            }
            for await (src, outcome, ms) in group {
                attempts.append(TrackResolveAttempt(source: src, success: outcome.error == nil && !outcome.tracks.isEmpty, latencyMs: ms, error: outcome.error))
                SourceHealthCenter.shared.recordSearch(source: src, latencyMs: ms, error: outcome.error)
                candidates.append(contentsOf: outcome.tracks)
            }
        }

        if let best = TrackMatcher.pickBest(candidates: candidates, target: target, sourcePriority: priority) {
            return TrackResolveOutcome(track: best, usedDirectIdentity: false, attempts: attempts)
        }
        let who = target.artistText.isEmpty ? "未知歌手" : target.artistText
        throw TrackResolveError.notFound("未找到《\(target.title)》- \(who) 的严格匹配音源（歌手或时长不一致），已跳过")
    }

    /// 电脑后端模式：只从后端返回的搜索结果里取严格匹配项，绝不取未校验的首个结果。
    static func pickRemote(candidates: [Track], target: TrackIdentity, sourcePriority: [String]) throws -> Track {
        if let best = TrackMatcher.pickBest(candidates: candidates, target: target, sourcePriority: sourcePriority) {
            return best
        }
        let who = target.artistText.isEmpty ? "未知歌手" : target.artistText
        throw TrackResolveError.notFound("未找到《\(target.title)》- \(who) 的严格匹配音源（歌手或时长不一致），已跳过")
    }
}
