//
//  ModBackendRouter.swift
//  MishengFull
//
//  Swift 端 musicdl 模组后端路由：把 Android Go 进程 127.0.0.1:5098 的 /api/* 语义
// 用 Shared/ 复用模块（LocalBackend / DownloadStore / LocalFileLibrary /
// PlaylistPackageLoader）重新实现。FullBridge.httpRequest 识别回环 5098 后移交本类。
//
// 固定接口（不得偏离，FullBridge.swift:8-13 约定）：
//  `final class ModBackendRouter: @unchecked Sendable {
//      static let shared = ModBackendRouter()
//      func handle(method: String, path: String, query: [String: String],
//                  headers: [String: String], body: Data)
//          async -> (status: Int, headers: [String: String], body: Data)
//  }`
//
//  ─────────────────────────────────────────────────────────────────────────
//  路由 / 字段依据（client.mjs，157KB，Resources/mods/musicdl/client.mjs）
//  ─────────────────────────────────────────────────────────────────────────
//  GET  /api/health            健康检查，读 health.ok                     :1353,1377
//  GET  /api/sources           {sources:[...], remote:[...]}               :1395,1396
//  GET  /api/search            {source, query, songs:[DTO]}                :1183,2093,2095
//  POST /api/audio             {url, quality, ext?, source?}               :1220-1239,1231-1239
//  POST /api/lyric             {lyric}                                     :1251-1254
//  GET  /api/cover?url=&source= 图片二进制（非 JSON）                       :1459
//  POST /api/download          {task, existing}                             :2135-2140
//  GET  /api/downloads         {tasks:[TaskDTO], active}                   :1465-1466
//  POST /api/downloads/<id>/cancel                                         :2828
//  POST /api/downloads/<id>/retry                                          :2836
//  DELETE /api/downloads/<id>                                              :2845
//  POST /api/downloads/cancel-batch {ids}                                  :2617
//  POST /api/downloads/clear-canceled                                      :2619
//  GET  /api/library           {items:[LibraryDTO], downloadDir}           :1490-1492
//  DELETE /api/library/<id>                                                :2815
//  POST /api/playlist/start    {jobId}                                     :2662-2663
//  GET  /api/playlist/job      {status, name, creator, source, link,
//                               trackCount, offset, hasMore, tracks}       :2670,2680,2671-2686
//
//  曲目 DTO 字段（Go musicdl-server/main.go:357-370 songDTO；client.mjs 消费处
//  :1096-1162,1544-1547）：id/title/artist/album/albumId/duration/cover/source/
//  ext/bitrate/vip/link/raw。raw 为 Go model.Song 形状字典（ID/Name/Artist/Album/
//  AlbumID/Duration/Cover/Source/Ext/Bitrate/IsVIP/Link/qqMid）。
//  任务 DTO 字段（Go downloads.go:24-48；client.mjs 消费处 :1522-1528,1645-1683,
//  2611-2615）：id/source/songId/raw/title/artist/album/cover/quality/qualityLabel/
//  status/progress/bytes/total/speed/error/file/filePath/ext/duration/size/
//  createdAt/updatedAt。
//  库 DTO 字段（Go downloads.go:55-74,544-562；client.mjs 消费处 :1138-1161,
//  1691-1702,2780）：id/title/artist/album/source/songId/originSource/originSongId/
//  raw/quality/qualityLabel/file/filePath/ext/size/duration/cover/hasLyric/addedAt。
//
//  实现分级：完整 / 降级 / 未实现见同目录 ModBackendRouter-NOTES.md（full/ 下）。
//
//  注意：Shared/ 为只读静态拷贝，本文件不修改任何 Shared 符号；缺的能力在本文件内
//  以最小补齐实现，不重命名、不覆盖已有类型。

import Foundation

// MARK: - 下载任务记录（本路由器自管，DownloadStore 内部 pendingTracks 不可读）

private struct ModDownloadRecord: Sendable {
    let source: String
    let songId: String
    let title: String
    let artist: String
    let album: String
    let cover: String
    let quality: String
    let qualityLabel: String
    let raw: [String: Any]
}

// MARK: - 来源映射（mod 音源 id ↔ LocalBackend 内部 client id）

private enum ModSource {
    /// mod 音源 id → LocalBackend 搜索客户端 id；kugou / qianqian 无 Shared 后端实现。
    static let toClient: [String: String] = [
        "migu": "MiguMusicClient",
        "kuwo": "KuwoMusicClient",
        "qq": "QQMusicClient",
        "netease": "NeteaseMusicClient",
    ]

    static let toMod: [String: String] = [
        "MiguMusicClient": "migu",
        "KuwoMusicClient": "kuwo",
        "QQMusicClient": "qq",
        "NeteaseMusicClient": "netease",
    ]

    /// 与 Go main.go sourceDisplay / fallbackQualities 对齐的静态元数据。
    static let display: [(id: String, name: String, short: String, mark: String,
                          color: String, qualities: [[String: Any]])] = [
        ("migu", "咪咕音乐", "咪咕", "咪", "#ff6b5e", [
            ["value": "lossless", "label": "无损音质", "format": "flac", "vip": true],
            ["value": "high", "label": "高品质 320k", "format": "mp3", "bitrate": 320],
            ["value": "standard", "label": "标准音质 128k", "format": "mp3", "bitrate": 128],
            ["value": "low", "label": "低品质 64k", "format": "mp3", "bitrate": 64],
        ]),
        ("kuwo", "酷我音乐", "酷我", "酷", "#f6b73c", [
            ["value": "hires", "label": "Hi-Res 无损", "format": "flac"],
            ["value": "high", "label": "高品质 320k", "format": "mp3", "bitrate": 320],
            ["value": "standard", "label": "标准音质 128k", "format": "mp3", "bitrate": 128],
        ]),
        ("qq", "QQ 音乐", "QQ", "Q", "#39c5bb", [
            ["value": "lossless", "label": "无损 FLAC", "format": "flac", "vip": true],
            ["value": "high", "label": "高品质 320k", "format": "mp3", "bitrate": 320],
            ["value": "standard", "label": "标准音质 128k", "format": "mp3", "bitrate": 128],
        ]),
        ("kugou", "酷狗音乐", "酷狗", "K", "#4aa3ff", [
            ["value": "lossless", "label": "无损 FLAC", "format": "flac", "vip": true],
            ["value": "high", "label": "高品质 320k", "format": "mp3", "bitrate": 320],
            ["value": "standard", "label": "标准音质 128k", "format": "mp3", "bitrate": 128],
        ]),
        ("qianqian", "千千音乐", "千千", "千", "#56c7a8", [
            ["value": "lossless", "label": "无损 FLAC", "format": "flac", "vip": true],
            ["value": "high", "label": "高品质 320k", "format": "mp3", "bitrate": 320],
            ["value": "standard", "label": "标准音质 128k", "format": "mp3", "bitrate": 128],
        ]),
        ("netease", "网易云音乐", "网易云", "云", "#e65050", [
            ["value": "high", "label": "高品质 320k", "format": "mp3", "bitrate": 320],
            ["value": "higher", "label": "较高品质 192k", "format": "mp3", "bitrate": 192],
            ["value": "standard", "label": "标准音质 128k", "format": "mp3", "bitrate": 128],
        ]),
    ]

    static let remoteIDs: [String] = display.map { $0.id }
}

// MARK: - 路由器

final class ModBackendRouter: @unchecked Sendable {

    static let shared = ModBackendRouter()

    /// 串行队列保护自管的下载任务记录与本地文件代理登记表。
    private let lock = NSLock()
    private var downloadRecords: [String: ModDownloadRecord] = [:]
    private var fileTargets: [String: LocalProxyServer.Target] = [:]
    /// 歌单曲目 compositeID → LocalBackend 注册 token 缓存（懒注册后复用，避免重复搜索）。
    private var playlistTokens: [String: String] = [:]

    private let playlistStore = ModBackendPlaylistStore()

    private let startedAt = Date()
    private let backendLock = NSLock()
    private var backendStarted = false

    /// 本地文件（已下载 / 导入）音频代理：独立 LocalProxyServer 实例，避免改动 Shared。
    private let fileProxy = LocalProxyServer()
    private let fileProxyLock = NSLock()
    private var fileProxyPort: UInt16 = 0

    private let coverSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }()

    private init() {}

    // MARK: - 入口

    func handle(method: String, path: String, query: [String: String],
                headers: [String: String], body: Data) async
        -> (status: Int, headers: [String: String], body: Data)
    {
        let method = method.uppercased()
        let path = Self.normalizePath(path)

        do {
            switch (method, path) {
            case ("GET", "/api/health"):
                return Self.json(200, Self.healthPayload(startedAt: startedAt))

            case ("GET", "/api/sources"):
                return Self.json(200, Self.sourcesPayload())

            case ("GET", "/api/search"):
                return try await handleSearch(query: query)

            case ("POST", "/api/audio"):
                return try await handleAudio(body: body)

            case ("POST", "/api/lyric"):
                return try await handleLyric(body: body)

            case ("GET", "/api/cover"):
                return await handleCover(query: query)

            case ("POST", "/api/download"):
                return try await handleDownloadCreate(body: body)

            case ("GET", "/api/downloads"):
                return await handleDownloads()

            case ("POST", "/api/downloads/cancel-batch"):
                return try await handleCancelBatch(body: body)

            case ("POST", "/api/downloads/clear-canceled"):
                return await handleClearCanceled()

            case ("POST", "/api/playlist/start"):
                return try await handlePlaylistStart(body: body)

            case ("GET", "/api/playlist/job"):
                return await handlePlaylistJob(query: query)

            default:
                break
            }

            // 带尾段参数的路由：/api/downloads/<id>/cancel|retry|delete、/api/library/<id>
            if let action = Self.downloadAction(path: path) {
                return try await handleDownloadAction(id: action.id, action: action.action, method: method, body: body)
            }
            if let libraryID = Self.tailID(path: path, prefix: "/api/library/") {
                return await handleLibraryAction(id: libraryID, method: method)
            }
            if Self.pathHasPrefix(path, prefix: "/api/downloads/") || path == "/api/downloads" {
                return Self.json(404, ["error": "not_found"])
            }
            if Self.pathHasPrefix(path, prefix: "/api/library/") {
                return Self.json(404, ["error": "not_found"])
            }

            return Self.json(404, ["error": "not_found"])
        } catch {
            let message = Self.errorMessage(error)
            return Self.json(502, ["error": message])
        }
    }

    // MARK: - 健康检查 / 音源

    private static func healthPayload(startedAt: Date) -> [String: Any] {
        let uptime = Int(Date().timeIntervalSince(startedAt))
        return [
            "ok": true,
            "app": "folia-musicdl",
            "version": "2.4.0",
            "build": "swift-port",
            "port": 5098,
            "downloadDir": Self.downloadsDirURL().path,
            "startedAt": Int(startedAt.timeIntervalSince1970),
            "uptimeSec": uptime,
            "hotfix": ["version": "2026.12.24.1"],
        ]
    }

    /// 与 DownloadStore.downloadsDirectory 同路径，避免跨 actor 读取 MainActor 隔离属性。
    private static func downloadsDirURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("Misheng", isDirectory: true)
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    private static func sourcesPayload() -> [String: Any] {
        let list: [[String: Any]] = ModSource.display.map { entry in
            [
                "id": entry.id,
                "name": entry.name,
                "short": entry.short,
                "mark": entry.mark,
                "color": entry.color,
                "defaultQuality": "high",
                "qualities": entry.qualities,
            ]
        }
        return ["sources": list, "remote": ModSource.remoteIDs]
    }

    // MARK: - 搜索

    private func handleSearch(query: [String: String]) async throws -> (Int, [String: String], Data) {
        let q = (query["q"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let source = (query["source"] ?? "migu").lowercased()
        guard !q.isEmpty else {
            throw ModBackendError.message("请输入要搜索的歌曲或歌手")
        }
        guard let client = ModSource.toClient[source] else {
            throw ModBackendError.message("不支持的音源: \(source)")
        }
        let outcome = await LocalBackend.shared.search(client: client, keyword: q)
        if let error = outcome.error, !error.isEmpty {
            throw ModBackendError.message(error)
        }
        let dtos = outcome.tracks.map { Self.songDTO($0, source: source) }
        return Self.json(200, ["source": source, "query": q, "songs": dtos])
    }

    private static func songDTO(_ track: Track, source: String) -> [String: Any] {
        let durationSec = track.durationSeconds
        let cover = track.coverURL
        let raw: [String: Any] = [
            "ID": track.token,
            "Name": track.songName,
            "Artist": track.singers,
            "Album": track.album,
            "AlbumID": "",
            "Duration": durationSec,
            "Cover": cover,
            "Source": source,
            "Ext": track.ext,
            "Bitrate": 0,
            "IsVIP": false,
            "Link": "",
            "qqMid": track.qqMid,
        ]
        return [
            "id": track.token,
            "title": track.songName,
            "artist": track.singers,
            "album": track.album,
            "albumId": "",
            "duration": durationSec,
            "cover": Self.coverProxyURL(cover, source: source),
            "source": source,
            "ext": track.ext,
            "bitrate": 0,
            "vip": false,
            "link": "",
            "raw": raw,
        ]
    }

    // MARK: - 播放地址

    private func handleAudio(body: Data) async throws -> (Int, [String: String], Data) {
        let req = Self.decode(body)
        let source = Self.string(req["source"]).lowercased()
        let id = Self.string(req["id"])
        let quality = Self.string(req["quality"])
        let raw = Self.dict(req["raw"])
        let rawSource = Self.string(raw["Source"]).lowercased()
        let rawID = Self.string(raw["ID"])

        let isLocal = source == "local" || rawSource == "local"
            || id.hasPrefix("local:") || rawID.hasPrefix("local:")
        if isLocal {
            let localID = id.hasPrefix("local:") ? String(id.dropFirst(6))
                : (rawID.hasPrefix("local:") ? String(rawID.dropFirst(6)) : id)
            guard let fileURL = await Self.libraryFileURL(localID: localID) else {
                throw ModBackendError.message("找不到已下载的歌曲文件")
            }
            let ext = fileURL.pathExtension.lowercased()
            let proxyURL = await self.registerLocalFile(fileURL: fileURL)
            return Self.json(200, [
                "url": proxyURL,
                "quality": "lossless",
                "ext": ext,
                "source": "local",
            ])
        }

        let initialToken = id.isEmpty ? rawID : id
        guard !initialToken.isEmpty else {
            throw ModBackendError.message("缺少歌曲信息")
        }
        try await ensureBackendStarted()

        // 搜索得到的曲目已是 LocalBackend 注册 token；歌单曲目 compositeID 未注册，按 raw 懒注册。
        let effectiveSource = source.isEmpty ? rawSource : source
        let token = try await ensureRegisteredToken(token: initialToken, raw: raw, source: effectiveSource)

        let stream = try await LocalBackend.shared.resolve(token: token, quality: quality)
        let proxyURL = LocalBackend.shared.streamURL(for: token)?.absoluteString ?? stream.url.absoluteString
        let mappedQuality = Self.mappedQuality(stream.lossless ? "lossless" : quality)
        return Self.json(200, [
            "url": proxyURL,
            "quality": mappedQuality,
            "ext": stream.ext,
            "source": source,
        ])
    }

    // MARK: - 歌单曲目懒注册

    /// 把请求里的歌曲 ID 解析成 LocalBackend 可用的注册 token。
    /// - 已在 LocalBackend 注册（搜索/之前的懒注册）→ 直接返回；
    /// - 歌单 compositeID：QQ 且有 qqMid 时用 registerQQTrack；其余音源用「标题 歌手」搜索 +
    ///   TrackMatcher 严格匹配（歌名相等 + 歌手交集 + 时长容差，无歌手不兜底）后取其 token；
    /// - 匹配失败抛出明确的「未找到匹配音源」错误，而不是泛化未知错误。
    private func ensureRegisteredToken(token: String, raw: [String: Any], source: String) async throws -> String {
        if LocalBackend.shared.info(for: token) != nil { return token }

        lock.lock()
        let cached = playlistTokens[token]
        lock.unlock()
        if let cached, LocalBackend.shared.info(for: cached) != nil { return cached }

        let title = Self.string(raw["Name"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let artists = Self.string(raw["Artist"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let album = Self.string(raw["Album"])
        let cover = Self.string(raw["Cover"])
        let durationSec = Self.intValue(raw["Duration"])
        let durationMs = durationSec > 0 ? durationSec * 1000 : 0
        let qqMid = Self.string(raw["qqMid"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let src = source.isEmpty ? Self.string(raw["Source"]).lowercased() : source.lowercased()

        guard !title.isEmpty else {
            throw ModBackendError.message("未找到匹配音源（歌单曲目缺少标题）")
        }

        // 1) QQ 且带 songmid：直接按 mid 注册（最可靠，不依赖搜索）。
        if src == "qq", !qqMid.isEmpty {
            let track = LocalBackend.shared.registerQQTrack(qqMid: qqMid, title: title, artists: artists,
                                                             album: album, durationMs: durationMs, coverURL: cover)
            cacheToken(track.token, for: token)
            return track.token
        }

        // 2) 其余音源：搜索「标题 歌手」并严格匹配。
        guard let client = ModSource.toClient[src] else {
            throw ModBackendError.message("未找到匹配音源（当前不支持音源：\(src)）")
        }
        let identity = TrackIdentity(title: title, artistsText: artists, album: album,
                                     durationMs: durationMs, qqMid: qqMid, coverURL: cover)
        var keywords: [String] = []
        let withArtist = [title, artists].filter { !$0.isEmpty }.joined(separator: " ")
        keywords.append(withArtist)
        if withArtist != title { keywords.append(title) }

        var lastError = ""
        for keyword in keywords {
            let outcome = await LocalBackend.shared.search(client: client, keyword: keyword)
            if let err = outcome.error, !err.isEmpty {
                lastError = err
                continue
            }
            var best: (track: Track, score: Int)?
            for candidate in outcome.tracks {
                guard let score = TrackMatcher.score(title: candidate.songName, artists: candidate.singers, album: candidate.album, durationSeconds: candidate.durationSeconds, target: identity) else { continue }
                if best == nil || score > best!.score { best = (candidate, score) }
            }
            if let chosen = best?.track {
                cacheToken(chosen.token, for: token)
                return chosen.token
            }
        }
        if !lastError.isEmpty {
            throw ModBackendError.message("未找到匹配音源（\(ModSource.toMod[client] ?? src) 搜索失败：\(lastError)）")
        }
        throw ModBackendError.message("未找到匹配音源（\(title) - \(artists.isEmpty ? "未知歌手" : artists)）")
    }

    private func cacheToken(_ resolved: String, for key: String) {
        lock.lock()
        playlistTokens[key] = resolved
        lock.unlock()
    }

    private static func mappedQuality(_ quality: String) -> String {
        switch quality.lowercased() {
        case "standard", "low": return "standard"
        case "higher", "high": return "high"
        case "lossless", "hires", "ultra": return quality.lowercased()
        default: return "high"
        }
    }

    // MARK: - 歌词

    private func handleLyric(body: Data) async throws -> (Int, [String: String], Data) {
        let req = Self.decode(body)
        let raw = Self.dict(req["raw"])
        let localID = Self.string(req["localId"]).replacingOccurrences(of: "^local:", with: "", options: .regularExpression)

        if !localID.isEmpty {
            if let text = await Self.libraryLyric(localID: localID), !text.isEmpty {
                return Self.json(200, ["lyric": text])
            }
            return Self.json(200, ["lyric": ""])
        }

        let source = Self.string(req["source"]).lowercased()
        let initialToken = Self.string(raw["ID"]).isEmpty ? Self.string(req["id"]) : Self.string(raw["ID"])
        guard !initialToken.isEmpty else {
            throw ModBackendError.message("缺少歌曲信息")
        }
        try await ensureBackendStarted()
        let effectiveSource = source.isEmpty ? Self.string(raw["Source"]).lowercased() : source
        let token = try await ensureRegisteredToken(token: initialToken, raw: raw, source: effectiveSource)
        let text = await LocalBackend.shared.lyric(token: token)
        return Self.json(200, ["lyric": text.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    // MARK: - 封面代理（二进制回包）

    private func handleCover(query: [String: String]) async -> (Int, [String: String], Data) {
        let rawURL = (query["url"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard rawURL.hasPrefix("http://") || rawURL.hasPrefix("https://") else {
            return Self.json(404, ["error": "not_found"])
        }
        guard let url = URL(string: rawURL) else {
            return Self.json(404, ["error": "not_found"])
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36",
                         forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await coverSession.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode), !data.isEmpty else {
                return Self.json(404, ["error": "not_found"])
            }
            var mime = http.value(forHTTPHeaderField: "Content-Type") ?? "image/jpeg"
            if !mime.hasPrefix("image/") { mime = "image/jpeg" }
            return (200, ["Content-Type": mime, "Cache-Control": "public, max-age=86400"], data)
        } catch {
            return Self.json(404, ["error": "not_found"])
        }
    }

    // MARK: - 下载：创建 / 列表 / 动作

    private func handleDownloadCreate(body: Data) async throws -> (Int, [String: String], Data) {
        let req = Self.decode(body)
        let source = Self.string(req["source"]).lowercased()
        let id = Self.string(req["id"])
        let quality = Self.string(req["quality"])
        let qualityLabel = Self.string(req["qualityLabel"])
        let raw = Self.dict(req["raw"])
        let rawID = Self.string(raw["ID"])
        let songID = id.isEmpty ? rawID : id

        guard !source.isEmpty, source != "local" else {
            throw ModBackendError.message("不支持的下载音源")
        }
        guard !songID.isEmpty, !Self.string(raw["Name"]).isEmpty else {
            throw ModBackendError.message("缺少歌曲信息，无法下载")
        }

        let record = ModDownloadRecord(
            source: source,
            songId: songID,
            title: Self.string(raw["Name"]),
            artist: Self.string(raw["Artist"]),
            album: Self.string(raw["Album"]),
            cover: Self.string(raw["Cover"]),
            quality: quality,
            qualityLabel: qualityLabel,
            raw: raw
        )

        let key = Self.stableKey(record: record)
        let existing: Bool = await MainActor.run {
            let track = Self.buildTrack(record: record, token: songID)
            if DownloadStore.shared.isDownloaded(track) { return true }
            DownloadStore.shared.download(track: track, quality: quality)
            return false
        }

        lock.lock()
        downloadRecords[key] = record
        lock.unlock()

        let dto = Self.taskDTO(record: record, id: key, status: existing ? "done" : "queued",
                               progress: existing ? 1 : 0, error: nil)
        return Self.json(200, ["task": dto, "existing": existing])
    }

    private func handleDownloads() async -> (Int, [String: String], Data) {
        let snapshot = await MainActor.run { () -> (items: [DownloadItem], states: [String: DownloadState]) in
            (DownloadStore.shared.items, DownloadStore.shared.states)
        }

        var tasks: [[String: Any]] = []
        var active = 0

        // 已完成入库的条目（来自 DownloadStore.items）。
        for item in snapshot.items {
            tasks.append(Self.libraryDTO(item: item, status: "done"))
        }

        // 队列中 / 进行中 / 失败的记录（自管记录 + DownloadStore 状态机）。
        lock.lock()
        let records = downloadRecords
        lock.unlock()

        for (key, record) in records {
            let state = snapshot.states[key]
            let status: String
            let progress: Double
            let error: String?
            switch state {
            case .queued:
                status = "queued"; progress = 0; error = nil
            case .downloading(let p):
                status = "downloading"; progress = p; error = nil
            case .paused:
                status = "canceled"; progress = 0; error = nil
            case .completed:
                status = "done"; progress = 1; error = nil
            case .failed(let message):
                status = "error"; progress = 0; error = message
            case nil:
                status = "queued"; progress = 0; error = nil
            }
            if status == "queued" || status == "downloading" { active += 1 }
            tasks.append(Self.taskDTO(record: record, id: key, status: status,
                                      progress: progress, error: error))
        }

        return Self.json(200, ["tasks": tasks, "active": active])
    }

    private func handleCancelBatch(body: Data) async throws -> (Int, [String: String], Data) {
        let req = Self.decode(body)
        let ids: [String] = (req["ids"] as? [String]) ?? []
        await MainActor.run {
            for id in ids { DownloadStore.shared.pause(id: id) }
        }
        lock.lock()
        for id in ids { downloadRecords.removeValue(forKey: id) }
        lock.unlock()
        return Self.json(200, ["ok": true, "count": ids.count])
    }

    private func handleClearCanceled() async -> (Int, [String: String], Data) {
        lock.lock()
        let keys = downloadRecords.keys
        lock.unlock()
        await MainActor.run {
            for id in keys { DownloadStore.shared.pause(id: id) }
        }
        lock.lock()
        downloadRecords.removeAll()
        lock.unlock()
        return Self.json(200, ["ok": true])
    }

    private func handleDownloadAction(id: String, action: String,
                                      method: String, body: Data) async throws -> (Int, [String: String], Data) {
        let key = Self.recordKey(for: id)
        switch action {
        case "cancel":
            await MainActor.run { DownloadStore.shared.pause(id: id) }
            lock.lock(); downloadRecords[key] = nil; lock.unlock()
            return Self.json(200, ["ok": true, "id": id])
        case "retry":
            lock.lock()
            let record = downloadRecords[key]
            lock.unlock()
            let quality = record?.quality ?? "high"
            await MainActor.run {
                guard let record else { return }
                let track = Self.buildTrack(record: record, token: record.songId)
                DownloadStore.shared.retry(track: track, quality: quality)
            }
            return Self.json(200, ["ok": true, "id": id])
        default:
            break
        }

        // DELETE /api/downloads/<id>
        if method == "DELETE" {
            await MainActor.run { DownloadStore.shared.delete(id: id) }
            lock.lock(); downloadRecords[key] = nil; lock.unlock()
            return Self.json(200, ["ok": true, "id": id])
        }
        throw ModBackendError.message("未知操作")
    }

    private func handleLibraryAction(id: String, method: String) async -> (Int, [String: String], Data) {
        if method == "DELETE" {
            await MainActor.run {
                DownloadStore.shared.delete(id: id)
                LocalFileLibrary.shared.delete(id: id)
            }
            return Self.json(200, ["ok": true, "id": id])
        }
        return Self.json(404, ["error": "not_found"])
    }

    // MARK: - 歌单解析任务（异步 job + 分页轮询）

    private func handlePlaylistStart(body: Data) async throws -> (Int, [String: String], Data) {
        let req = Self.decode(body)
        let text = Self.string(req["text"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw ModBackendError.message("请粘贴歌单链接或分享文本")
        }
        let jobId = await playlistStore.start(text: text)
        return Self.json(200, ["jobId": jobId])
    }

    private func handlePlaylistJob(query: [String: String]) async -> (Int, [String: String], Data) {
        guard let id = query["id"], !id.isEmpty else {
            return Self.json(400, ["error": "缺少任务编号"])
        }
        let offset = max(0, Int(query["offset"] ?? "0") ?? 0)
        let limit = Self.normalizeLimit(query["limit"])
        let snapshot = await playlistStore.job(id: id, offset: offset, limit: limit)
        guard let snapshot else {
            return Self.json(404, ["error": "歌单任务已过期，请重新解析"])
        }
        return Self.json(200, snapshot.payload)
    }

    // MARK: - 库条目映射（DownloadStore / LocalFileLibrary）

    private static func libraryFileURL(localID: String) async -> URL? {
        await MainActor.run {
            if let item = DownloadStore.shared.items.first(where: { $0.id == localID }) {
                return Self.downloadsDirURL().appendingPathComponent(item.fileName)
            }
            if let item = LocalFileLibrary.shared.items.first(where: { $0.id == localID }) {
                return LocalFileLibrary.shared.fileURL(for: item)
            }
            return nil
        }
    }

    private static func libraryLyric(localID: String) async -> String? {
        await MainActor.run {
            if let item = DownloadStore.shared.items.first(where: { $0.id == localID }) {
                let track = DownloadStore.shared.itemTrack(item)
                return DownloadStore.shared.lyricText(for: track)
            }
            if let item = LocalFileLibrary.shared.items.first(where: { $0.id == localID }) {
                return LocalFileLibrary.shared.lyricText(for: item)
            }
            return nil
        }
    }

    private func registerLocalFile(fileURL: URL) async -> String {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let target = LocalProxyServer.Target(url: fileURL, headers: ["Accept-Ranges": "bytes"])
        fileProxyLock.lock()
        fileTargets[token] = target
        let started = fileProxyPort != 0
        fileProxyLock.unlock()

        if !started {
            do {
                let port = try await fileProxy.start()
                fileProxyLock.lock()
                fileProxyPort = port
                fileProxy.streamTarget = { [weak self] token in
                    guard let self else { return nil }
                    self.fileProxyLock.lock()
                    let target = self.fileTargets[token]
                    self.fileProxyLock.unlock()
                    return target
                }
                fileProxyLock.unlock()
            } catch {
                NSLog("[ModBackendRouter] fileProxy.start failed: \(error.localizedDescription)")
            }
        }
        fileProxyLock.lock()
        let port = fileProxyPort
        fileProxyLock.unlock()
        guard port != 0 else { return fileURL.absoluteString }
        return "http://127.0.0.1:\(port)/stream/\(token)"
    }

    // MARK: - DTO 拼装

    private static func taskDTO(record: ModDownloadRecord, id: String,
                                status: String, progress: Double, error: String?) -> [String: Any] {
        let duration = Self.intValue(record.raw["Duration"])
        return [
            "id": id,
            "source": record.source,
            "songId": record.songId,
            "raw": record.raw,
            "title": record.title,
            "artist": record.artist,
            "album": record.album,
            "cover": Self.coverProxyURL(record.cover, source: record.source),
            "quality": record.quality,
            "qualityLabel": record.qualityLabel,
            "status": status,
            "progress": min(1.0, max(0.0, progress)),
            "bytes": 0,
            "total": 0,
            "speed": 0,
            "error": error ?? "",
            "file": "",
            "filePath": "",
            "ext": Self.string(record.raw["Ext"]),
            "duration": duration,
            "size": 0,
            "createdAt": Int(Date().timeIntervalSince1970),
            "updatedAt": Int(Date().timeIntervalSince1970),
        ]
    }

    private static func libraryDTO(item: DownloadItem, status: String) -> [String: Any] {
        let fileURL = Self.downloadsDirURL().appendingPathComponent(item.fileName)
        let raw: [String: Any] = [
            "ID": item.id,
            "Name": item.title,
            "Artist": item.artists,
            "Album": item.album,
            "AlbumID": "",
            "Duration": max(0, item.durationMs / 1000),
            "Cover": item.coverURL,
            "Source": item.sourceShort,
            "Ext": item.ext,
            "Bitrate": 0,
            "IsVIP": false,
            "Link": "",
            "qqMid": item.qqMid,
        ]
        return [
            "id": item.id,
            "title": item.title,
            "artist": item.artists,
            "album": item.album,
            "source": Self.toModSource(item.sourceShort),
            "songId": item.id,
            "originSource": Self.toModSource(item.sourceShort),
            "originSongId": item.qqMid,
            "raw": raw,
            "quality": "",
            "qualityLabel": item.qualityLabel,
            "file": item.fileName,
            "filePath": fileURL.path,
            "ext": item.ext,
            "size": item.bytes,
            "duration": max(0, item.durationMs / 1000),
            "cover": item.coverURL,
            "hasLyric": !item.lyricFileName.isEmpty,
            "addedAt": Int(item.downloadedAt.timeIntervalSince1970),
            "status": status,
        ]
    }

    private static func stableKey(record: ModDownloadRecord) -> String {
        let durationSec = Self.intValue(record.raw["Duration"])
        let qqMid = Self.string(record.raw["qqMid"])
        return DownloadStoreAlgo.stableKey(
            title: record.title,
            singers: record.artist,
            durationSeconds: durationSec,
            qqMid: qqMid
        )
    }

    private static func buildTrack(record: ModDownloadRecord, token: String) -> Track {
        let durationSec = Self.intValue(record.raw["Duration"])
        return Track(
            token: token,
            source: record.source,
            sourceLabel: record.artist.isEmpty ? "未知艺人" : record.artist,
            songName: record.title,
            singers: record.artist,
            album: record.album,
            ext: Self.string(record.raw["Ext"]),
            fileSize: "",
            duration: "",
            coverURL: record.cover,
            hasLyric: true,
            lossless: false,
            quality: record.quality,
            qualityLabel: record.qualityLabel,
            qqMid: Self.string(record.raw["qqMid"]),
            providerId: record.source,
            durationMs: durationSec * 1000
        )
    }

    private static func toModSource(_ short: String) -> String {
        ModSource.toMod[short] ?? short
    }

    // MARK: - 后端启动

    private func ensureBackendStarted() async throws {
        backendLock.lock()
        if backendStarted { backendLock.unlock(); return }
        backendLock.unlock()
        do {
            _ = try await LocalBackend.shared.start()
            backendLock.lock()
            backendStarted = true
            backendLock.unlock()
        } catch {
            throw ModBackendError.message("本地音乐服务启动失败: \(Self.errorMessage(error))")
        }
    }

    // MARK: - 路由 / 解析工具

    private static func normalizePath(_ path: String) -> String {
        var p = path
        if let q = p.firstIndex(of: "?") { p = String(p[..<q]) }
        p = p.trimmingCharacters(in: .whitespaces)
        if !p.hasPrefix("/") { p = "/" + p }
        while p.hasSuffix("/") && p.count > 1 { p.removeLast() }
        return p
    }

    private static func pathHasPrefix(_ path: String, prefix: String) -> Bool {
        path == prefix || path.hasPrefix(prefix)
    }

    private static func tailID(path: String, prefix: String) -> String? {
        guard path.hasPrefix(prefix) else { return nil }
        let tail = String(path.dropFirst(prefix.count))
        return tail.isEmpty ? nil : tail
    }

    private static func downloadAction(path: String) -> (id: String, action: String)? {
        guard path.hasPrefix("/api/downloads/") else { return nil }
        let tail = String(path.dropFirst("/api/downloads/".count))
        let parts = tail.split(separator: "/").map(String.init)
        guard let id = parts.first, !id.isEmpty else { return nil }
        let action = parts.count > 1 ? parts[1] : ""
        guard ["cancel", "retry", ""].contains(action) else { return nil }
        return (id, action)
    }

    private static func recordKey(for id: String) -> String { id }

    private static func normalizeLimit(_ text: String?) -> Int {
        let n = Int(text ?? "100") ?? 100
        return min(200, max(1, n))
    }

    private static func decode(_ data: Data) -> [String: Any] {
        guard !data.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed),
              let dict = obj as? [String: Any] else { return [:] }
        return dict
    }

    private static func dict(_ value: Any?) -> [String: Any] {
        value as? [String: Any] ?? [:]
    }

    private static func string(_ value: Any?) -> String {
        guard let value else { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return String(describing: value)
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String, let number = Int(text) { return number }
        return 0
    }

    private static func coverProxyURL(_ rawURL: String, source: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let enc = { ($0 as String).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0 }
        return "/api/cover?url=\(enc(trimmed))&source=\(enc(source))"
    }

    private static func json(_ status: Int, _ body: Any) -> (Int, [String: String], Data) {
        let headers: [String: String] = ["Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store"]
        let data: Data
        if let encoded = try? JSONSerialization.data(withJSONObject: body, options: []) {
            data = encoded
        } else {
            data = Data("{\"error\":\"serialization failed\"}".utf8)
        }
        return (status, headers, data)
    }

    private static func errorMessage(_ error: Error) -> String {
        if let backend = error as? LocalBackendError { return backend.errorDescription ?? "服务错误" }
        if let backend = error as? ModBackendError { return backend.errorDescription ?? "服务错误" }
        if let localized = error as? LocalizedError, let text = localized.errorDescription { return text }
        return error.localizedDescription
    }
}

// MARK: - 错误类型

enum ModBackendError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}
