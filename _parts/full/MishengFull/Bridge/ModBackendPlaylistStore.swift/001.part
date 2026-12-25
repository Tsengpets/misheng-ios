//
//  ModBackendPlaylistStore.swift
//  MishengFull
//
//  歌单解析任务表（ModBackendRouter 复用）。actor 隔离保证任务状态并发安全：
//  /api/playlist/start 创建 pending 任务并在后台解析；/api/playlist/job 按
//  offset/limit 分页回包。
//
//  分级说明：Shared/PlaylistLibrary.swift 的 PlaylistPackageLoader 只支持
//  “觅声导出 JSON 歌单包直链”，不支持网易云 / QQ 网页公开歌单链接；本文件把
//  解析失败降级为 status=error（前端显示“歌单解析失败”，不白屏、不挂起）。

import Foundation

/// 分页快照（payload 为可直接 JSON 序列化的字典）。
struct ModPlaylistSnapshot: Sendable {
    let payload: [String: Any]
}

actor ModBackendPlaylistStore {

    private struct Job: Sendable {
        let id: String
        var status: String            // pending | done | error
        var error: String
        var name: String
        var creator: String
        var source: String
        var link: String
        var tracks: [[String: Any]]
        let createdAt: Date
    }

    private var jobs: [String: Job] = [:]
    private let pruneInterval: TimeInterval = 15 * 60

    /// 创建任务并在后台触发解析。返回 jobId。
    func start(text: String) -> String {
        let jobId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let link = Self.extractLink(from: text)
        let job = Job(
            id: jobId,
            status: "pending",
            error: "",
            name: "",
            creator: "",
            source: "",
            link: link,
            tracks: [],
            createdAt: Date()
        )
        jobs[jobId] = job
        pruneIfNeeded()

        let textCopy = text
        Task { [weak self] in
            await self?.resolve(jobId: jobId, text: textCopy)
        }
        return jobId
    }

    /// 取任务分页快照；任务不存在返回 nil。
    func job(id: String, offset: Int, limit: Int) -> ModPlaylistSnapshot? {
        guard var job = jobs[id] else { return nil }
        pruneIfNeeded()

        var payload: [String: Any] = [
            "jobId": id,
            "status": job.status,
            "source": job.source,
            "link": job.link,
            "name": job.name,
            "creator": job.creator,
        ]
        if job.status == "error" {
            payload["error"] = job.error
            return ModPlaylistSnapshot(payload: payload)
        }
        if job.status == "done" {
            let total = job.tracks.count
            let start = min(max(offset, 0), total)
            let end = min(start + limit, total)
            let page = Array(job.tracks[start..<end])
            payload["trackCount"] = total
            payload["offset"] = start
            payload["hasMore"] = end < total
            payload["tracks"] = page
        }
        return ModPlaylistSnapshot(payload: payload)
    }

    // MARK: - 解析

    private func resolve(jobId: String, text: String) async {
        do {
            let envelope = try await PlaylistPackageLoader.download(from: text)
            let first = envelope.playlists.first
            let tracks = (first?.tracks ?? []).compactMap { Self.dto(from: $0) }
            guard !tracks.isEmpty else {
                finish(jobId: jobId, status: "error", message: "歌单里没有找到歌曲，请确认链接是公开歌单",
                       name: "", creator: "", tracks: [])
                return
            }
            finish(jobId: jobId, status: "done", message: "",
                   name: first?.name ?? "导入的歌单",
                   creator: "",
                   tracks: tracks)
        } catch {
            let message = Self.friendlyError(error)
            finish(jobId: jobId, status: "error", message: message,
                   name: "", creator: "", tracks: [])
        }
    }

    private func finish(jobId: String, status: String, message: String,
                        name: String, creator: String, tracks: [[String: Any]]) {
        guard var job = jobs[jobId] else { return }
        job.status = status
        job.error = message
        job.name = name
        job.creator = creator
        job.source = Self.detectSource(link: job.link)
        job.tracks = tracks
        jobs[jobId] = job
    }

    // MARK: - 映射

    private static func dto(from track: PlaylistPackageTrack) -> [String: Any]? {
        let title = track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artists = track.artists ?? ""
        let album = track.album ?? ""
        let cover = track.coverUrl ?? ""
        let durationMs = track.durationMs
        let qqMid = track.providerData?.songmid ?? ""
        let localId = (track.providerData?.localId ?? track.provider ?? "").lowercased()
        let source = localId.isEmpty ? "migu" : localId

        let compositeID = "\(title)|\(artists)|\(album)|\(durationMs)"
        let raw: [String: Any] = [
            "ID": compositeID,
            "Name": title,
            "Artist": artists,
            "Album": album,
            "AlbumID": "",
            "Duration": max(0, durationMs / 1000),
            "Cover": cover,
            "Source": source,
            "Ext": "",
            "Bitrate": 0,
            "IsVIP": false,
            "Link": "",
            "qqMid": qqMid,
        ]
        return [
            "id": compositeID,
            "title": title,
            "artist": artists,
            "album": album,
            "albumId": "",
            "duration": max(0, durationMs / 1000),
            "cover": cover,
            "source": source,
            "ext": "",
            "bitrate": 0,
            "vip": false,
            "link": "",
            "raw": raw,
        ]
    }

    private static func extractLink(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = trimmed.range(of: #"https?://[^\s.,;)\]}>]+"#,
                                        options: .regularExpression) else {
            return trimmed
        }
        return String(trimmed[range])
    }

    private static func detectSource(link: String) -> String {
        let lower = link.lowercased()
        if lower.contains("163.com") || lower.contains("163cn.tv") { return "netease" }
        if lower.contains("y.qq.com") || lower.contains("qq.com") { return "qq" }
        if lower.contains("kuwo") { return "kuwo" }
        if lower.contains("kugou") { return "kugou" }
        return "migu"
    }

    private static func friendlyError(_ error: Error) -> String {
        if let playError = error as? PlaylistPackageError {
            return playError.errorDescription ?? "歌单解析失败"
        }
        let message = error.localizedDescription
        if message.contains("timeout") || message.contains("超时") {
            return "歌单解析超时，请稍后重试"
        }
        if message.isEmpty { return "歌单解析失败，请检查链接" }
        return String(message.prefix(140))
    }

    private func pruneIfNeeded() {
        let cutoff = Date().addingTimeInterval(-pruneInterval)
        jobs = jobs.filter { $0.value.createdAt > cutoff }
    }
}
