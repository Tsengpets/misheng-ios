import Foundation
import Combine
import AVFoundation

struct LocalAudioItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var fileName: String
    var title: String
    var artists: String
    var album: String
    var durationMs: Int
    var fileSize: Int64
    var addedAt: Date
    var originalName: String
}

@MainActor
final class LocalFileLibrary: ObservableObject {
    static let shared: LocalFileLibrary = LocalFileLibrary()
    static let tokenPrefix = "localfile-"

    @Published private(set) var items: [LocalAudioItem] = []

    var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.fileSize }
    }

    private let baseDir: URL
    private let indexFile: URL

    private static let allowedExtensions: Set<String> = [
        "mp3", "flac", "m4a", "wav", "aac", "ogg", "opus"
    ]

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        baseDir = appSupport.appendingPathComponent("Misheng", isDirectory: true)
            .appendingPathComponent("LocalAudio", isDirectory: true)
        indexFile = baseDir.appendingPathComponent("index.json")
        loadIndex()
    }

    // MARK: - Import

    @discardableResult
    func importFiles(urls: [URL]) async -> Int {
        var imported = 0
        for source in urls {
            let ok = await importOne(url: source)
            if ok { imported += 1 }
        }
        return imported
    }

    private func importOne(url: URL) async -> Bool {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        let ext = url.pathExtension.lowercased()
        guard Self.allowedExtensions.contains(ext) else { return false }

        let id = UUID().uuidString.lowercased()
        let fileName = "\(id).\(ext)"
        let dest = baseDir.appendingPathComponent(fileName)

        do {
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            return false
        }

        let size: Int64
        if let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path),
           let bytes = attrs[.size] as? Int64 {
            size = bytes
        } else if let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path),
                  let bytes = attrs[.size] as? NSNumber {
            size = bytes.int64Value
        } else {
            size = 0
        }

        let originalName = url.deletingPathExtension().lastPathComponent
        let parsed = Self.parseFileName(originalName)

        let durationMs = await probeDuration(url: dest)

        let item = LocalAudioItem(
            id: id,
            fileName: fileName,
            title: parsed.title,
            artists: parsed.artists,
            album: "",
            durationMs: durationMs,
            fileSize: size,
            addedAt: Date(),
            originalName: originalName
        )

        items.insert(item, at: 0)
        persist()
        return true
    }

    private func probeDuration(url: URL) async -> Int {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0 else { return 0 }
        return Int(duration.seconds * 1000)
    }

    // MARK: - Delete

    func delete(id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items[index]
        let audioURL = baseDir.appendingPathComponent(item.fileName)
        let lyricURL = baseDir.appendingPathComponent("\(id).lrc")
        try? FileManager.default.removeItem(at: audioURL)
        try? FileManager.default.removeItem(at: lyricURL)
        items.remove(at: index)
        persist()
    }

    // MARK: - Lookup

    func fileURL(for item: LocalAudioItem) -> URL? {
        let url = baseDir.appendingPathComponent(item.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileURL(forTrackToken token: String) -> URL? {
        guard token.hasPrefix(Self.tokenPrefix) else { return nil }
        let id = String(token.dropFirst(Self.tokenPrefix.count))
        guard let item = items.first(where: { $0.id == id }) else { return nil }
        return fileURL(for: item)
    }

    func track(for item: LocalAudioItem) -> Track {
        let ext = item.fileName.components(separatedBy: ".").last?.lowercased() ?? ""
        return Track(
            token: "\(Self.tokenPrefix)\(item.id)",
            source: "本地",
            sourceLabel: "本地文件",
            songName: item.title,
            singers: item.artists,
            album: item.album,
            ext: ext,
            fileSize: Self.byteText(item.fileSize),
            duration: Self.durationText(item.durationMs),
            coverURL: "",
            hasLyric: false,
            lossless: false,
            quality: "",
            qualityLabel: "本地",
            qqMid: "",
            providerId: "local",
            durationMs: item.durationMs
        )
    }

    var allTracks: [Track] {
        items.map { track(for: $0) }
    }

    func lyricText(for item: LocalAudioItem) -> String? {
        let candidates = [
            baseDir.appendingPathComponent("\(item.id).lrc"),
            baseDir.appendingPathComponent("\(item.originalName).lrc")
        ]
        for candidate in candidates {
            guard FileManager.default.fileExists(atPath: candidate.path),
                  let data = try? Data(contentsOf: candidate),
                  let text = String(data: data, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            return text
        }
        return nil
    }

    // MARK: - Persistence

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexFile) else {
            items = []
            return
        }
        let decoded = (try? JSONDecoder().decode([LocalAudioItem].self, from: data)) ?? []
        // 校验文件仍存在，缺失的条目丢弃并重写索引
        let valid = decoded.filter { FileManager.default.fileExists(atPath: baseDir.appendingPathComponent($0.fileName).path) }
        items = valid
        if valid.count != decoded.count {
            persist()
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(items)
            try data.write(to: indexFile, options: .atomic)
        } catch {
            // 本地索引写入失败不阻塞播放
        }
    }

    // MARK: - Helpers

    private static func parseFileName(_ name: String) -> (title: String, artists: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (title: "未知曲目", artists: "未知艺人") }

        let separators = [" - ", " – ", " — ", "－", "·"]
        for separator in separators {
            guard let range = trimmed.range(of: separator) else { continue }
            let left = trimmed[trimmed.startIndex..<range.lowerBound]
            let right = trimmed[range.upperBound..<trimmed.endIndex]
            let leftText = left.trimmingCharacters(in: .whitespacesAndNewlines)
            let rightText = right.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !leftText.isEmpty, !rightText.isEmpty else { break }
            // 常规命名约定：「歌手 - 歌名」
            return (title: rightText, artists: leftText)
        }
        return (title: trimmed, artists: "未知艺人")
    }

    private static func durationText(_ ms: Int) -> String {
        guard ms > 0 else { return "0:00" }
        let total = ms / 1000
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static func byteText(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: bytes)
    }
}
