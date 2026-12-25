import Foundation

/// 搜索结果合并后的一组：同名、同艺人指纹的多音源曲目归并为一行。
/// variants 至少含 primary，且包含组内全部去重后的 Track（首项即 primary）。
struct SearchGroup: Identifiable, Hashable, Sendable {
    let id: String
    let primary: Track
    let variants: [Track]

    var count: Int { variants.count }
}

/// 搜索合并分组逻辑（Foundation-only，两端共用）。
/// 规则：
/// - 分组键 = 标准化歌名 + "|" + 艺人指纹；艺人指纹为歌手 token 集合中字典序最小者，空则 "?"；
/// - 组输出保持各组在输入中首次出现的顺序；
/// - 组内去重完全重复项（同 providerId/同 source、同 songName、同 singers、同时长、同 qqMid），其余全部保留；
/// - 组内按 sourcePriority 升序排序，优先级相同保持原始顺序（稳定）；primary = variants.first。
enum SearchGrouper {
    static func groupKey(for track: Track) -> String {
        let title = TrackMatcher.normalize(track.songName)
        let tokens = TrackMatcher.artistTokens(track.singers)
        let fingerprint = tokens.min() ?? "?"
        return "\(title)|\(fingerprint)"
    }

    static func group(_ tracks: [Track], sourcePriority: [String]) -> [SearchGroup] {
        var order: [String] = []
        var buckets: [String: [Track]] = [:]

        for track in tracks {
            let key = groupKey(for: track)
            if buckets[key] == nil {
                order.append(key)
            }
            buckets[key, default: []].append(track)
        }

        var groups: [SearchGroup] = []
        for key in order {
            let members = dedupe(buckets[key] ?? [])
            // 基于原始下标的稳定排序：先比优先级，相同则保持原序。
            let sorted = members.enumerated().sorted { a, b in
                let pa = priorityIndex(of: a.element, in: sourcePriority)
                let pb = priorityIndex(of: b.element, in: sourcePriority)
                if pa != pb { return pa < pb }
                return a.offset < b.offset
            }.map { $0.element }

            guard let primary = sorted.first else { continue }
            groups.append(SearchGroup(id: key, primary: primary, variants: sorted))
        }
        return groups
    }

    /// 返回 (分组行数, 全部 variant 总数)。
    static func summary(_ groups: [SearchGroup]) -> (lines: Int, total: Int) {
        (groups.count, groups.reduce(0) { $0 + $1.variants.count })
    }

    // MARK: - Private

    private static func priorityIndex(of track: Track, in priority: [String]) -> Int {
        let provider = track.providerId.isEmpty ? track.source : track.providerId
        return TrackMatcher.priorityIndex(of: provider, in: priority)
    }

    private static func dedupe(_ tracks: [Track]) -> [Track] {
        var seen = Set<DedupKey>()
        var result: [Track] = []
        for track in tracks {
            let key = DedupKey(track: track)
            if seen.insert(key).inserted {
                result.append(track)
            }
        }
        return result
    }
}

private struct DedupKey: Hashable {
    let providerId: String
    let source: String
    let songName: String
    let singers: String
    let durationSeconds: Int
    let qqMid: String

    init(track: Track) {
        providerId = track.providerId
        source = track.source
        songName = track.songName
        singers = track.singers
        durationSeconds = track.durationSeconds
        qqMid = track.qqMid
    }
}
