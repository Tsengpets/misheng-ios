import Foundation

// MARK: - 歌单体检结果类型

struct PlaylistHealthIssue: Identifiable, Hashable, Sendable {
    let id: String
    let playlistID: String
    let trackKey: String
    let title: String
    let message: String
    let fixable: Bool
    let fixed: Bool
}

struct PlaylistHealthReport: Sendable {
    let playlistID: String
    let totalBefore: Int
    let totalAfter: Int
    let issues: [PlaylistHealthIssue]

    var fixedCount: Int { issues.filter { $0.fixed }.count }
    var remaining: [PlaylistHealthIssue] { issues.filter { !$0.fixed } }
}

extension PlaylistLibraryStore {

    // MARK: - 创建 / 改名 / 删除 / 整体写入

    @discardableResult
    func createPlaylist(name: String) -> LocalPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "未命名歌单" : trimmed
        let playlist = LocalPlaylist(
            id: "local-\(UUID().uuidString.lowercased())",
            name: finalName,
            coverURL: "",
            sourceURL: "",
            updatedAt: Date(),
            tracks: []
        )
        playlists.insert(playlist, at: 0)
        LocalPlaylistStorage.save(playlists)
        return playlist
    }

    func renamePlaylist(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = trimmed
        playlists[idx].updatedAt = Date()
        LocalPlaylistStorage.save(playlists)
    }

    func deletePlaylist(id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        // S13 并行实现：记录本地删除墓碑（签名固定）
        SyncStore.shared.recordLocalDelete(id: id)
        playlists.remove(at: idx)
        if activePlaylistID == id {
            activePlaylistID = nil
        }
        LocalPlaylistStorage.save(playlists)
    }

    @discardableResult
    func upsertPlaylist(id: String, name: String, coverURL: String = "", sourceURL: String = "", tracks: [LocalPlaylistTrack]) -> LocalPlaylist {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "未命名歌单" : trimmedName
        if let idx = playlists.firstIndex(where: { $0.id == id }) {
            var existing = playlists[idx]
            existing.name = finalName
            existing.coverURL = coverURL
            existing.sourceURL = sourceURL
            existing.tracks = tracks
            existing.updatedAt = Date()
            playlists[idx] = existing
            LocalPlaylistStorage.save(playlists)
            return existing
        }
        let playlist = LocalPlaylist(
            id: id,
            name: finalName,
            coverURL: coverURL,
            sourceURL: sourceURL,
            updatedAt: Date(),
            tracks: tracks
        )
        playlists.insert(playlist, at: 0)
        LocalPlaylistStorage.save(playlists)
        return playlist
    }

    // MARK: - 曲目增删移动

    @discardableResult
    func addTrack(_ track: LocalPlaylistTrack, toPlaylist id: String) -> Bool {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return false }
        var playlist = playlists[idx]
        if let existingIndex = playlist.tracks.firstIndex(where: { Self.tracksDuplicate(lhs: track, rhs: $0) }) {
            // 已存在：移到顶部，不重复
            playlist.tracks.remove(at: existingIndex)
            playlist.tracks.insert(track, at: 0)
        } else {
            playlist.tracks.insert(track, at: 0)
        }
        playlist.updatedAt = Date()
        playlists[idx] = playlist
        LocalPlaylistStorage.save(playlists)
        return true
    }

    func removeTrack(key: String, fromPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        var playlist = playlists[idx]
        let before = playlist.tracks.count
        playlist.tracks.removeAll { $0.key == key }
        guard playlist.tracks.count != before else { return }
        playlist.updatedAt = Date()
        playlists[idx] = playlist
        LocalPlaylistStorage.save(playlists)
    }

    func moveTrack(from index: Int, to targetIndex: Int, inPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        var playlist = playlists[idx]
        guard playlist.tracks.indices.contains(index) else { return }
        let clampedTarget = min(max(targetIndex, 0), playlist.tracks.count - 1)
        let moved = playlist.tracks.remove(at: index)
        playlist.tracks.insert(moved, at: clampedTarget)
        playlist.updatedAt = Date()
        playlists[idx] = playlist
        LocalPlaylistStorage.save(playlists)
    }

    func moveTrackToTop(key: String, inPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        var playlist = playlists[idx]
        guard let trackIdx = playlist.tracks.firstIndex(where: { $0.key == key }) else { return }
        let moved = playlist.tracks.remove(at: trackIdx)
        playlist.tracks.insert(moved, at: 0)
        playlist.updatedAt = Date()
        playlists[idx] = playlist
        LocalPlaylistStorage.save(playlists)
    }

    // MARK: - 日推归档与汇总

    func ensureDailyArchive(date: String, tracks: [LocalPlaylistTrack]) -> LocalPlaylist {
        let deduped = Self.dedupeTracks(tracks)
        return upsertPlaylist(id: "daily-\(date)", name: "日推 \(date)", tracks: deduped)
    }

    @discardableResult
    func rebuildDailyAggregate() -> LocalPlaylist? {
        let children = playlists
            .filter { $0.id.hasPrefix("daily-") && $0.id != "daily-aggregate" }
            .sorted { Self.dailyDateSuffix(from: $0.name) > Self.dailyDateSuffix(from: $1.name) }
        guard !children.isEmpty else { return nil }

        var seenQQ = Set<String>()
        var seenComposite = Set<String>()
        var tracks: [LocalPlaylistTrack] = []
        for playlist in children {
            for track in playlist.tracks {
                let composite = Self.compositeKey(title: track.title, artists: track.artists, durationMs: track.durationMs)
                if !track.qqMid.isEmpty {
                    if seenQQ.contains(track.qqMid) { continue }
                    seenQQ.insert(track.qqMid)
                } else if seenComposite.contains(composite) {
                    continue
                }
                seenComposite.insert(composite)
                tracks.append(track)
            }
        }
        return upsertPlaylist(id: "daily-aggregate", name: "日推汇总", tracks: tracks)
    }

    // MARK: - 体检与修复

    func healthCheck(playlistID: String, autoFix: Bool) -> PlaylistHealthReport {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else {
            return PlaylistHealthReport(playlistID: playlistID, totalBefore: 0, totalAfter: 0, issues: [])
        }
        let original = playlists[idx].tracks
        let totalBefore = original.count

        var issues: [PlaylistHealthIssue] = []
        var kept: [LocalPlaylistTrack] = []
        var seenKeys = Set<String>()
        var seenQQ = Set<String>()
        var seenComposite = Set<String>()

        for (index, track) in original.enumerated() {
            let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let artist = track.artists.trimmingCharacters(in: .whitespacesAndNewlines)
            let composite = Self.compositeKey(title: track.title, artists: track.artists, durationMs: track.durationMs)
            let issueBase = "\(playlistID):\(index):\(track.key):\(title)"
            var dropped = false
            var finalTrack = track

            // ① 空标题（可修：autoFix 时移除）
            if title.isEmpty {
                issues.append(PlaylistHealthIssue(
                    id: "\(issueBase):empty-title",
                    playlistID: playlistID,
                    trackKey: track.key,
                    title: track.title,
                    message: "标题为空",
                    fixable: true,
                    fixed: autoFix
                ))
                if autoFix { dropped = true }
            }

            // ② 艺人未知/为空（不可修，仅提示）
            if !dropped, artist.isEmpty || artist == "未知艺人" {
                issues.append(PlaylistHealthIssue(
                    id: "\(issueBase):unknown-artist",
                    playlistID: playlistID,
                    trackKey: track.key,
                    title: track.title,
                    message: "艺人信息缺失或为未知艺人",
                    fixable: false,
                    fixed: false
                ))
            }

            // ③ QQ 身份缺失（不可修，仅提示）
            if !dropped,
               track.qqMid.isEmpty,
               track.localId == "qq",
               track.provider.lowercased().contains("qq") {
                issues.append(PlaylistHealthIssue(
                    id: "\(issueBase):missing-qq-mid",
                    playlistID: playlistID,
                    trackKey: track.key,
                    title: track.title,
                    message: "QQ 曲目缺少 songmid",
                    fixable: false,
                    fixed: false
                ))
            }

            // ⑤ 时长缺失（不可修，仅提示）
            if !dropped, track.durationMs <= 0 {
                issues.append(PlaylistHealthIssue(
                    id: "\(issueBase):bad-duration",
                    playlistID: playlistID,
                    trackKey: track.key,
                    title: track.title,
                    message: "时长信息缺失",
                    fixable: false,
                    fixed: false
                ))
            }

            // ④ 重复条目（可修：autoFix 时移除后续重复项，保留首个）
            let isDuplicate: Bool
            if !track.key.isEmpty, seenKeys.contains(track.key) {
                isDuplicate = true
            } else if !track.qqMid.isEmpty, seenQQ.contains(track.qqMid) {
                isDuplicate = true
            } else if seenComposite.contains(composite) {
                isDuplicate = true
            } else {
                isDuplicate = false
            }

            if !dropped, isDuplicate {
                issues.append(PlaylistHealthIssue(
                    id: "\(issueBase):duplicate",
                    playlistID: playlistID,
                    trackKey: track.key,
                    title: track.title,
                    message: "重复条目",
                    fixable: true,
                    fixed: autoFix
                ))
                if autoFix { dropped = true }
            }

            // ⑥ key 为空（可修：autoFix 时补全）
            if !dropped, track.key.isEmpty {
                issues.append(PlaylistHealthIssue(
                    id: "\(issueBase):empty-key",
                    playlistID: playlistID,
                    trackKey: track.key,
                    title: track.title,
                    message: "曲目标识 key 为空",
                    fixable: true,
                    fixed: autoFix
                ))
                if autoFix {
                    let filledKey = "fixed:\(title)|\(artist)|\(track.durationMs)"
                    finalTrack = LocalPlaylistTrack(
                        title: finalTrack.title,
                        artists: finalTrack.artists,
                        album: finalTrack.album,
                        durationMs: finalTrack.durationMs,
                        coverURL: finalTrack.coverURL,
                        provider: finalTrack.provider,
                        localId: finalTrack.localId,
                        qqMid: finalTrack.qqMid,
                        key: filledKey
                    )
                }
            }

            if !dropped {
                kept.append(finalTrack)
                if !finalTrack.key.isEmpty { seenKeys.insert(finalTrack.key) }
                if !finalTrack.qqMid.isEmpty { seenQQ.insert(finalTrack.qqMid) }
                seenComposite.insert(composite)
            }
        }

        if autoFix {
            playlists[idx].tracks = kept
            playlists[idx].updatedAt = Date()
            LocalPlaylistStorage.save(playlists)
        }

        return PlaylistHealthReport(
            playlistID: playlistID,
            totalBefore: totalBefore,
            totalAfter: autoFix ? kept.count : totalBefore,
            issues: issues
        )
    }

    // MARK: - 整体替换（云同步应用）

    func replaceAll(with list: [LocalPlaylist]) {
        playlists = list
        if let active = activePlaylistID, !list.contains(where: { $0.id == active }) {
            activePlaylistID = nil
        }
        LocalPlaylistStorage.save(playlists)
    }

    // MARK: - 公开歌单导入（独立模式）

    @discardableResult
    func importPublicPlaylistAsLocal(url raw: String, in player: PlayerStore) async -> LocalPlaylist? {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else {
            errorMessage = "请先粘贴歌单链接"
            return nil
        }
        guard player.isStandalone else {
            errorMessage = "当前为电脑后端模式，公开歌单导入仅支持独立运行"
            return nil
        }
        do {
            let result = try await LocalBackend.shared.parsePlaylist(url: link)
            let pid = "public-\(Self.fnv1a64Hex(link))"
            let tracks: [LocalPlaylistTrack] = result.tracks.enumerated().map { index, item in
                LocalPlaylistTrack(
                    title: item.title,
                    artists: item.artists.joined(separator: " / "),
                    album: item.album,
                    durationMs: item.durationMs,
                    coverURL: item.coverURL,
                    provider: "public.\(result.source ?? "")",
                    localId: item.qqMid.isEmpty ? "" : "qq",
                    qqMid: item.qqMid,
                    key: "public:\(pid):\(index)"
                )
            }
            guard !tracks.isEmpty else {
                errorMessage = "歌单中没有可读取的曲目"
                return nil
            }
            let trimmedName = (result.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let playlist = upsertPlaylist(
                id: pid,
                name: trimmedName.isEmpty ? "公开歌单" : trimmedName,
                coverURL: result.coverURL ?? "",
                sourceURL: link,
                tracks: tracks
            )
            errorMessage = nil
            return playlist
        } catch {
            errorMessage = LocalBackend.message(for: error)
            return nil
        }
    }

    // MARK: - Track 映射

    func makeLocalTrack(from track: Track, playlistID: String) -> LocalPlaylistTrack? {
        let title = track.songName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let durationMs = track.durationMs > 0 ? track.durationMs : track.durationSeconds * 1000
        let provider = track.providerId.isEmpty ? track.source : track.providerId
        let localId: String
        if !track.qqMid.isEmpty {
            localId = "qq"
        } else {
            let lower = track.providerId.lowercased()
            localId = ["qq", "migu", "netease", "kuwo"].contains(lower) ? lower : ""
        }
        let key = "local:\(playlistID):\(UUID().uuidString.lowercased())"
        return LocalPlaylistTrack(
            title: title,
            artists: track.singers,
            album: track.album,
            durationMs: durationMs,
            coverURL: track.coverURL,
            provider: provider,
            localId: localId,
            qqMid: track.qqMid,
            key: key
        )
    }

    // MARK: - 私有辅助

    private static func compositeKey(title: String, artists: String, durationMs: Int) -> String {
        "\(title)|\(artists)|\(durationMs)"
    }

    private static func tracksDuplicate(lhs: LocalPlaylistTrack, rhs: LocalPlaylistTrack) -> Bool {
        if !lhs.key.isEmpty, lhs.key == rhs.key { return true }
        if !lhs.qqMid.isEmpty, lhs.qqMid == rhs.qqMid { return true }
        if compositeKey(title: lhs.title, artists: lhs.artists, durationMs: lhs.durationMs)
            == compositeKey(title: rhs.title, artists: rhs.artists, durationMs: rhs.durationMs) {
            return true
        }
        return false
    }

    private static func dedupeTracks(_ tracks: [LocalPlaylistTrack]) -> [LocalPlaylistTrack] {
        var seenKeys = Set<String>()
        var seenQQ = Set<String>()
        var seenComposite = Set<String>()
        var result: [LocalPlaylistTrack] = []
        for track in tracks {
            let composite = compositeKey(title: track.title, artists: track.artists, durationMs: track.durationMs)
            if !track.key.isEmpty, seenKeys.contains(track.key) { continue }
            if !track.qqMid.isEmpty, seenQQ.contains(track.qqMid) { continue }
            if seenComposite.contains(composite) { continue }
            if !track.key.isEmpty { seenKeys.insert(track.key) }
            if !track.qqMid.isEmpty { seenQQ.insert(track.qqMid) }
            seenComposite.insert(composite)
            result.append(track)
        }
        return result
    }

    private static func dailyDateSuffix(from name: String) -> String {
        name.components(separatedBy: " ").last ?? ""
    }

    /// FNV-1a 64 位十六进制（本地稳定键，不使用 hashValue，跨进程一致）
    private static func fnv1a64Hex(_ text: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}
