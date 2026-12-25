import Foundation

/// 一首歌的“原曲身份”，用于严格匹配、直连解析与下载键计算。
struct TrackIdentity: Sendable, Hashable {
    let title: String
    let artists: [String]
    let album: String
    let durationMs: Int
    let qqMid: String
    let localId: String
    let coverURL: String

    init(title: String, artists: [String], album: String = "", durationMs: Int = 0, qqMid: String = "", localId: String = "", coverURL: String = "") {
        self.title = title
        self.artists = artists
        self.album = album
        self.durationMs = durationMs
        self.qqMid = qqMid
        self.localId = localId
        self.coverURL = coverURL
    }

    init(title: String, artistsText: String, album: String = "", durationMs: Int = 0, qqMid: String = "", localId: String = "", coverURL: String = "") {
        self.init(title: title, artists: TrackMatcher.splitArtists(artistsText), album: album, durationMs: durationMs, qqMid: qqMid, localId: localId, coverURL: coverURL)
    }

    init(track: Track) {
        let dur = track.durationMs > 0 ? track.durationMs : track.durationSeconds * 1000
        self.init(title: track.songName, artists: TrackMatcher.splitArtists(track.singers), album: track.album, durationMs: dur, qqMid: track.qqMid, localId: track.providerId, coverURL: track.coverURL)
    }

    var artistText: String { artists.joined(separator: " / ") }
    var hasKnownArtist: Bool { artists.contains { !$0.isEmpty && !TrackMatcher.isUnknownArtist($0) } }
}

enum DurationVerdict: String, Sendable {
    case ok
    case unknown
    case mismatch
}

/// 严格匹配规则（两端共用：独立模式 PlayerStore / LocalBackend，电脑后端模式 resolveAndPlay）。
/// 规则：
/// 1. 歌名标准化后必须完全相等；
/// 2. 目标带歌手信息时，歌手标准化后必须至少有一个共同艺人（支持 feat./ft./&/、/, 等拆分）；
/// 3. 时长差 <= max(5 秒, 目标时长 3%) 才算匹配；同名同歌手但时长差过大判不匹配；
/// 4. 目标没有歌手信息时，必须歌手匹配或时长已核验，否则拒绝（宁可提示失败，不播错人）。
/// 5. 专辑名相同加分。
enum TrackMatcher {
    static let unknownArtists: Set<String> = ["未知艺人", "未知歌手", "未知", "unknown", "unknow", "variousartists", "群星", "佚名", "unknownartist"]
    static let artistSeparatorCharacters = CharacterSet(charactersIn: "/、,&，;；|+×")
    private static let featRegex = try? NSRegularExpression(pattern: "(?i)\\b(feat|feat\\.|ft|ft\\.|featuring|with|vs|vs\\.|and)\\b", options: [])

    static func isUnknownArtist(_ raw: String) -> Bool {
        let n = normalize(raw)
        if n.isEmpty { return true }
        return unknownArtists.contains(n)
    }

    /// 标准化：转小写，去掉空白、标点与符号（中英文标点都算 punctuation）。
    static func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        var scalars = String.UnicodeScalarView()
        for scalar in lowered.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            if CharacterSet.punctuationCharacters.contains(scalar) { continue }
            if CharacterSet.symbols.contains(scalar) { continue }
            scalars.append(scalar)
        }
        return String(scalars)
    }

    static func splitArtists(_ raw: String) -> [String] {
        var text = raw
        if let regex = featRegex {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "|")
        }
        return text.components(separatedBy: artistSeparatorCharacters)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func artistTokens(_ raw: String) -> Set<String> {
        var result = Set<String>()
        for part in splitArtists(raw) {
            if isUnknownArtist(part) { continue }
            let n = normalize(part)
            if !n.isEmpty { result.insert(n) }
        }
        return result
    }

    static func artistsMatch(target: [String], candidateArtists: String) -> Bool {
        var targetTokens = Set<String>()
        for artist in target where !isUnknownArtist(artist) {
            for part in splitArtists(artist) {
                if isUnknownArtist(part) { continue }
                let n = normalize(part)
                if !n.isEmpty { targetTokens.insert(n) }
            }
        }
        let candidateTokens = artistTokens(candidateArtists)
        guard !targetTokens.isEmpty, !candidateTokens.isEmpty else { return false }
        return !targetTokens.isDisjoint(with: candidateTokens)
    }

    static func durationVerdict(targetMs: Int, candidateSeconds: Int) -> DurationVerdict {
        guard targetMs > 0, candidateSeconds > 0 else { return .unknown }
        let targetSeconds = Double(targetMs) / 1000.0
        let diff = abs(targetSeconds - Double(candidateSeconds))
        let tolerance = max(5.0, targetSeconds * 0.03)
        return diff <= tolerance ? .ok : .mismatch
    }

    /// 返回 nil 表示不是同一首（禁止匹配）；分数越高越可信。
    static func score(title: String, artists: String, album: String, durationSeconds: Int, target: TrackIdentity) -> Int? {
        let tn = normalize(target.title)
        let cn = normalize(title)
        guard !tn.isEmpty, cn == tn else { return nil }
        let targetHasArtist = target.hasKnownArtist
        let artistOK = artistsMatch(target: target.artists, candidateArtists: artists)
        if targetHasArtist && !artistOK { return nil }
        let verdict = durationVerdict(targetMs: target.durationMs, candidateSeconds: durationSeconds)
        if verdict == .mismatch { return nil }
        if !targetHasArtist && !artistOK && verdict != .ok { return nil }
        var score = 100
        if artistOK { score += 40 }
        if verdict == .ok { score += 25 }
        let ta = normalize(target.album)
        let ca = normalize(album)
        if !ta.isEmpty && ta == ca { score += 10 }
        return score
    }

    static func score(title: String, artists: String, album: String, durationSeconds: Int, target: Track) -> Int? {
        score(title: title, artists: artists, album: album, durationSeconds: durationSeconds, target: TrackIdentity(track: target))
    }

    static func score(candidate: Track, target: Track) -> Int? {
        score(title: candidate.songName, artists: candidate.singers, album: candidate.album, durationSeconds: candidate.durationSeconds, target: TrackIdentity(track: target))
    }

    static func shortLabel(for client: String) -> String {
        switch client {
        case "QQMusicClient": return "qq"
        case "MiguMusicClient": return "咪咕"
        case "KuwoMusicClient": return "酷我"
        case "NeteaseMusicClient": return "网易云"
        default: return client.lowercased()
        }
    }

    static func clientId(forShort short: String) -> String {
        switch short.lowercased() {
        case "qq": return "QQMusicClient"
        case "咪咕": return "MiguMusicClient"
        case "酷我": return "KuwoMusicClient"
        case "网易云": return "NeteaseMusicClient"
        default: return short
        }
    }

    static func priorityIndex(of providerId: String, in priority: [String]) -> Int {
        if !providerId.isEmpty, let idx = priority.firstIndex(of: providerId) { return idx }
        let mapped = clientId(forShort: providerId)
        if !mapped.isEmpty, let idx = priority.firstIndex(of: mapped) { return idx }
        return priority.count + 1
    }

    /// 通用最佳匹配：严格过滤后用“匹配分 + 原曲身份一致 + 音源优先级”排序。
    static func pickBest<T>(_ candidates: [T], target: TrackIdentity, sourcePriority: [String],
                            title: (T) -> String, artists: (T) -> String, album: (T) -> String,
                            durationSeconds: (T) -> Int, providerId: (T) -> String, qqMid: (T) -> String) -> T? {
        var best: T?
        var bestScore = Int.min
        var bestPriority = Int.max
        for candidate in candidates {
            guard let base = score(title: title(candidate), artists: artists(candidate), album: album(candidate), durationSeconds: durationSeconds(candidate), target: target) else { continue }
            var total = base
            let mid = qqMid(candidate)
            if !target.qqMid.isEmpty && !mid.isEmpty && mid == target.qqMid { total += 60 }
            let p = priorityIndex(of: providerId(candidate), in: sourcePriority)
            if total > bestScore || (total == bestScore && p < bestPriority) {
                best = candidate
                bestScore = total
                bestPriority = p
            }
        }
        return best
    }

    static func pickBest(candidates: [Track], target: TrackIdentity, sourcePriority: [String]) -> Track? {
        pickBest(candidates, target: target, sourcePriority: sourcePriority,
                 title: { $0.songName }, artists: { $0.singers }, album: { $0.album },
                 durationSeconds: { $0.durationSeconds },
                 providerId: { $0.providerId.isEmpty ? clientId(forShort: $0.source) : $0.providerId },
                 qqMid: { $0.qqMid })
    }
}