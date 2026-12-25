import Foundation
import Combine

// MARK: - 下载状态

enum DownloadState: Equatable, Sendable {
    case queued
    case downloading(progress: Double)
    case paused
    case completed
    case failed(String)
}

// MARK: - 已下载条目

struct DownloadItem: Codable, Identifiable, Hashable, Sendable {
    let id: String                // 稳定键
    let title: String
    let artists: String
    let album: String
    let coverURL: String
    let qqMid: String
    let providerId: String
    let durationMs: Int
    let sourceLabel: String
    let sourceShort: String
    let qualityLabel: String
    let ext: String
    let lossless: Bool
    var fileName: String          // 相对 Downloads 目录的文件名，如 "<hex>.mp3"
    var lyricFileName: String     // 无歌词时 ""
    var bytes: Int64
    var downloadedAt: Date
}

// MARK: - 纯算法（Foundation-only，便于 Linux 验证）

enum DownloadStoreAlgo {
    /// FNV-1a 64 位，输出小写十六进制（不用 hashValue，跨进程稳定）。
    static func fnv1a64Hex(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    /// 稳定键：qqMid 非空 → "qq:<mid>"；否则 "规范化歌名|首位艺人规范化|时长秒"。
    static func stableKey(title: String, singers: String, durationSeconds: Int, qqMid: String) -> String {
        if !qqMid.isEmpty {
            return "qq:\(qqMid)"
        }
        let titleNorm = TrackMatcher.normalize(title)
        let artists = TrackMatcher.splitArtists(singers)
        let firstRaw = artists.first ?? ""
        let artistNorm: String
        if firstRaw.isEmpty || TrackMatcher.isUnknownArtist(firstRaw) {
            artistNorm = "unknown"
        } else {
            artistNorm = TrackMatcher.normalize(firstRaw)
        }
        return "\(titleNorm)|\(artistNorm)|\(durationSeconds)"
    }

    static func durationText(_ ms: Int) -> String {
        guard ms > 0 else { return "" }
        let total = ms / 1000
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func byteString(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

// MARK: - 下载仓库

@MainActor
final class DownloadStore: ObservableObject {
    static let shared = DownloadStore()

    @Published private(set) var items: [DownloadItem] = []
    @Published private(set) var states: [String: DownloadState] = [:]
    @Published private(set) var pendingOrder: [String] = []

    private var tasks: [String: Task<Void, Never>] = [:]
    private var pendingTracks: [String: Track] = [:]
    private var pendingQuality: [String: String] = [:]
    private var activeCount = 0
    private let maxActive = 2

    // MARK: 目录与索引

    var downloadsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("Misheng", isDirectory: true)
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    private var indexURL: URL {
        downloadsDirectory.appendingPathComponent("index.json")
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
    }

    var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.bytes }
    }

    // MARK: 初始化

    private init() {
        let loaded = Self.loadIndex()
        let fm = FileManager.default
        var kept: [DownloadItem] = []
        for item in loaded {
            let audio = downloadsDirectory.appendingPathComponent(item.fileName)
            if fm.fileExists(atPath: audio.path) {
                kept.append(item)
            }
        }
        items = kept
        if kept.count != loaded.count {
            persistIndex()
        }
    }

    // MARK: 稳定键与匹配

    static func key(for track: Track) -> String {
        DownloadStoreAlgo.stableKey(
            title: track.songName,
            singers: track.singers,
            durationSeconds: track.durationSeconds,
            qqMid: track.qqMid
        )
    }

    func item(for track: Track) -> DownloadItem? {
        let key = Self.key(for: track)
        if let exact = items.first(where: { $0.id == key }) {
            return exact
        }
        // 回退匹配：同名 + 同首位艺人 + 时长差 <= 5s；目标无歌手信息时不校验艺人。
        let targetTitle = TrackMatcher.normalize(track.songName)
        guard !targetTitle.isEmpty else { return nil }
        let targetArtists = TrackMatcher.splitArtists(track.singers)
        let targetFirstRaw = targetArtists.first ?? ""
        let targetKnownArtist = !targetFirstRaw.isEmpty && !TrackMatcher.isUnknownArtist(targetFirstRaw)
        let targetFirstNorm = TrackMatcher.normalize(targetFirstRaw)
        let targetMs = track.durationMs > 0 ? track.durationMs : track.durationSeconds * 1000

        return items.first { item in
            guard TrackMatcher.normalize(item.title) == targetTitle else { return false }
            if targetKnownArtist {
                let itemFirstRaw = TrackMatcher.splitArtists(item.artists).first ?? ""
                guard !itemFirstRaw.isEmpty,
                      !TrackMatcher.isUnknownArtist(itemFirstRaw),
                      TrackMatcher.normalize(itemFirstRaw) == targetFirstNorm else { return false }
            }
            if targetMs > 0, item.durationMs > 0, abs(item.durationMs - targetMs) > 5000 {
                return false
            }
            return true
        }
    }

    func offlineTrack(for track: Track) -> Track? {
        guard let item = item(for: track) else { return nil }
        return itemTrack(item)
    }

    func itemTrack(_ item: DownloadItem) -> Track {
        Track(
            token: "offline-\(item.id)",
            source: item.sourceShort,
            sourceLabel: item.sourceLabel,
            songName: item.title,
            singers: item.artists,
            album: item.album,
            ext: item.ext,
            fileSize: DownloadStoreAlgo.byteString(item.bytes),
            duration: DownloadStoreAlgo.durationText(item.durationMs),
            coverURL: item.coverURL,
            hasLyric: !item.lyricFileName.isEmpty,
            lossless: item.lossless,
            quality: "",
            qualityLabel: item.qualityLabel,
            qqMid: item.qqMid,
            providerId: item.providerId,
            durationMs: item.durationMs
        )
    }

    func localFileURL(for track: Track) -> URL? {
        guard let item = item(for: track) else { return nil }
        let url = downloadsDirectory.appendingPathComponent(item.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func lyricText(for track: Track) -> String? {
        guard let item = item(for: track), !item.lyricFileName.isEmpty else { return nil }
        let url = downloadsDirectory.appendingPathComponent(item.lyricFileName)
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8),
              !text.isEmpty else { return nil }
        return text
    }

    func isDownloaded(_ track: Track) -> Bool {
        item(for: track) != nil
    }

    // MARK: 队列操作

    func download(track: Track, quality: String) {
        let key = Self.key(for: track)
        if let state = states[key], case .completed = state { return }
        pendingTracks[key] = track
        pendingQuality[key] = quality
        states[key] = .queued
        if !pendingOrder.contains(key) {
            pendingOrder.append(key)
        }
        pump()
    }

    func downloadAll(tracks: [Track], quality: String) {
        for track in tracks {
            download(track: track, quality: quality)
        }
    }

    func pause(id: String) {
        guard let task = tasks[id] else { return }
        task.cancel()
        states[id] = .paused
    }

    func resume(id: String, quality: String) {
        guard pendingTracks[id] != nil else { return }
        pendingQuality[id] = quality
        states[id] = .queued
        if !pendingOrder.contains(id) {
            pendingOrder.append(id)
        }
        pump()
    }

    func retry(track: Track, quality: String) {
        let key = Self.key(for: track)
        pendingTracks[key] = track
        pendingQuality[key] = quality
        states[key] = .queued
        if !pendingOrder.contains(key) {
            pendingOrder.append(key)
        }
        pump()
    }

    func delete(id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        let fm = FileManager.default
        if let item = items.first(where: { $0.id == id }) {
            try? fm.removeItem(at: downloadsDirectory.appendingPathComponent(item.fileName))
            if !item.lyricFileName.isEmpty {
                try? fm.removeItem(at: downloadsDirectory.appendingPathComponent(item.lyricFileName))
            }
        }
        items.removeAll { $0.id == id }
        states.removeValue(forKey: id)
        pendingOrder.removeAll { $0 == id }
        pendingTracks.removeValue(forKey: id)
        pendingQuality.removeValue(forKey: id)
        persistIndex()
    }

    func deleteAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        activeCount = 0
        let fm = FileManager.default
        if let contents = try? fm.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: nil) {
            for url in contents {
                try? fm.removeItem(at: url)
            }
        }
        items = []
        states = [:]
        pendingOrder = []
        pendingTracks = [:]
        pendingQuality = [:]
        persistIndex()
    }

    func cancelAll() {
        for id in pendingOrder {
            tasks[id]?.cancel()
        }
        tasks.removeAll()
        activeCount = 0
        for id in pendingOrder {
            states.removeValue(forKey: id)
            pendingTracks.removeValue(forKey: id)
            pendingQuality.removeValue(forKey: id)
        }
        pendingOrder = []
    }

    // MARK: 队列调度（最多 2 并发）

    private func pump() {
        for id in pendingOrder {
            guard activeCount < maxActive else { break }
            guard states[id] == .queued else { continue }
            guard tasks[id] == nil else { continue }
            guard let track = pendingTracks[id], let quality = pendingQuality[id] else { continue }
            activeCount += 1
            tasks[id] = Task { [weak self] in
                await self?.runDownload(id: id, track: track, quality: quality)
                guard let self else { return }
                self.activeCount -= 1
                self.pump()
            }
        }
    }

    private func runDownload(id: String, track: Track, quality: String) async {
        defer { tasks[id] = nil }
        let tempURL = downloadsDirectory.appendingPathComponent(".\(id).tmp")
        var resolved: Track = track

        do {
            // 1. 解析：占位曲目走严格匹配解析；已带身份的曲目直接使用。
            if track.isPlaylistPlaceholder {
                let outcome = try await TrackResolver.resolveLocal(
                    target: TrackIdentity(track: track),
                    sourcePriority: SourceHealthCenter.shared.priorityOrder(),
                    quality: quality
                )
                resolved = outcome.track
            }

            // 2. 取流地址与 headers。
            let stream = try await LocalBackend.shared.resolve(token: resolved.token, quality: quality)

            // 3. 流式下载到临时文件。
            try ensureDirectory()
            if !FileManager.default.createFile(atPath: tempURL.path, contents: nil) {
                throw LocalBackendError.message("无法创建临时下载文件")
            }
            var request = URLRequest(url: stream.url)
            request.timeoutInterval = 60
            for (field, value) in stream.headers {
                request.setValue(value, forHTTPHeaderField: field)
            }

            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                throw LocalBackendError.message("音源返回 HTTP \(code)，下载失败")
            }

            let handle = try FileHandle(forWritingTo: tempURL)
            defer { try? handle.close() }
            var buffer = Data()
            var written: Int64 = 0
            let total = Int64(http.expectedContentLength)
            var lastUpdate = Date()

            for try await byte in bytes {
                if Task.isCancelled { break }
                buffer.append(byte)
                written += 1
                if buffer.count >= 64 * 1024 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
                if total > 0 {
                    let now = Date()
                    if now.timeIntervalSince(lastUpdate) > 0.3 {
                        lastUpdate = now
                        states[id] = .downloading(progress: min(1.0, Double(written) / Double(total)))
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            buffer.removeAll(keepingCapacity: true)
            try handle.close()

            if Task.isCancelled {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            // 4. 原子移动到正式文件。
            let ext = stream.ext.isEmpty
                ? (response.suggestedFilename?.pathExtension.isEmpty == false
                    ? (response.suggestedFilename?.pathExtension ?? "mp3") : "mp3")
                : stream.ext
            let hex = DownloadStoreAlgo.fnv1a64Hex(id)
            let fileName = "\(hex).\(ext)"
            let destURL = downloadsDirectory.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: destURL)
            try FileManager.default.moveItem(at: tempURL, to: destURL)

            let attrs = (try? FileManager.default.attributesOfItem(atPath: destURL.path))
            let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? written

            // 5. 离线歌词缓存（失败不影响音频入库）。
            let lyric = await LocalBackend.shared.lyric(token: resolved.token)
            var lyricFileName = ""
            if !lyric.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let lyricURL = downloadsDirectory.appendingPathComponent("\(hex).lrc")
                if let data = lyric.data(using: .utf8) {
                    try? data.write(to: lyricURL, options: .atomic)
                    lyricFileName = lyricURL.lastPathComponent
                }
            }

            let durationMs = resolved.durationMs > 0 ? resolved.durationMs : resolved.durationSeconds * 1000
            let item = DownloadItem(
                id: id,
                title: resolved.songName,
                artists: resolved.singers,
                album: resolved.album,
                coverURL: resolved.coverURL,
                qqMid: resolved.qqMid,
                providerId: resolved.providerId,
                durationMs: durationMs,
                sourceLabel: resolved.sourceLabel,
                sourceShort: resolved.source,
                qualityLabel: stream.qualityLabel,
                ext: ext,
                lossless: stream.lossless,
                fileName: fileName,
                lyricFileName: lyricFileName,
                bytes: fileSize,
                downloadedAt: Date()
            )

            items.removeAll { $0.id == id }
            items.append(item)
            states[id] = .completed
            pendingOrder.removeAll { $0 == id }
            pendingTracks.removeValue(forKey: id)
            pendingQuality.removeValue(forKey: id)
            persistIndex()
        } catch {
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }
            try? FileManager.default.removeItem(at: tempURL)
            let message = LocalBackend.message(for: error)
            states[id] = .failed(message)
            if !pendingOrder.contains(id) {
                pendingOrder.append(id)
            }
        }
    }

    // MARK: 索引持久化

    private static func loadIndex() -> [DownloadItem] {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base
            .appendingPathComponent("Misheng", isDirectory: true)
            .appendingPathComponent("Downloads", isDirectory: true)
        let index = dir.appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: index) else { return [] }
        return (try? JSONDecoder().decode([DownloadItem].self, from: data)) ?? []
    }

    private func persistIndex() {
        do {
            try ensureDirectory()
            let data = try JSONEncoder().encode(items)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            // 本地索引写入失败不影响已下载音频。
        }
    }
}
