import Foundation
import Combine

@MainActor
final class PlaylistLibraryStore: ObservableObject {
    @Published var playlists: [LocalPlaylist] = []
    @Published var activePlaylistID: String?
    @Published var packageURL: String = UserDefaults.standard.string(forKey: "misheng.playlist.package.url") ?? ""
    @Published var isSyncing: Bool = false
    @Published var errorMessage: String?

    init() {
        playlists = LocalPlaylistStorage.load()
    }

    func importFromLink(url raw: String, player: PlayerStore) async -> Bool {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else {
            errorMessage = "请先粘贴歌单链接或歌单包直链"
            return false
        }
        if PlaylistPackageLoader.isPublicPlaylistLink(link) {
            if player.isStandalone {
                if let saved = await importPublicPlaylistAsLocal(url: link, in: player) {
                    open(id: saved.id, in: player)
                    player.toastMessage("已导入并保存歌单「\(saved.name)」，共 \(saved.tracks.count) 首")
                    return true
                }
                if errorMessage == nil { errorMessage = player.playlistImportError }
                return false
            }
            let ok = await player.importPlaylist(url: link)
            if !ok { errorMessage = player.playlistImportError }
            return ok
        }
        return await syncPackage(url: link, player: player)
    }

    func syncPackage(url raw: String, player: PlayerStore) async -> Bool {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else {
            errorMessage = "请先粘贴歌单包 JSON 直链"
            return false
        }
        guard !isSyncing else { return false }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }
        do {
            let envelope = try await PlaylistPackageLoader.download(from: link)
            let imported = PlaylistPackageLoader.makeLocalPlaylists(from: envelope, sourceURL: link)
            guard !imported.isEmpty else {
                errorMessage = "歌单包里没有可读取的曲目"
                return false
            }
            playlists = imported
            LocalPlaylistStorage.save(imported)
            packageURL = link
            UserDefaults.standard.set(link, forKey: "misheng.playlist.package.url")
            open(id: imported[0].id, in: player)
            let total = imported.reduce(0) { $0 + $1.tracks.count }
            player.toastMessage("已同步 \(imported.count) 个歌单，共 \(total) 首")
            return true
        } catch {
            if Task.isCancelled { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func refresh(player: PlayerStore) async -> Bool {
        guard !packageURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "还没有歌单包链接，请先粘贴电脑导出的 JSON 直链"
            return false
        }
        return await syncPackage(url: packageURL, player: player)
    }

    func open(id: String, in player: PlayerStore) {
        guard let playlist = playlists.first(where: { $0.id == id }) else { return }
        player.cancelSearch()
        activePlaylistID = playlist.id
        let list = playlist.tracks.enumerated().map { index, item in
            Track(localTrack: item, index: index)
        }
        player.tracks = list
        player.searchGroups = []
        player.hasSearched = true
        player.searchError = nil
        player.searchStatus = "「\(playlist.name)」共 \(list.count) 首 · 点歌曲自动匹配音源"
        player.toastMessage("已打开歌单「\(playlist.name)」")
    }
}

struct PlaylistPackageEnvelope: Decodable, Sendable {
    let schema: String?
    let version: Int?
    let exportedAt: String?
    let playlists: [PlaylistPackageItem]
}

struct PlaylistPackageItem: Decodable, Sendable {
    let id: String?
    let name: String?
    let coverUrl: String?
    let updatedAt: Double?
    let tracks: [PlaylistPackageTrack]

    enum CodingKeys: String, CodingKey {
        case id, name, coverUrl, updatedAt, tracks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decode(String.self, forKey: .id)
        name = try? c.decode(String.self, forKey: .name)
        coverUrl = try? c.decode(String.self, forKey: .coverUrl)
        updatedAt = (try? c.decode(Double.self, forKey: .updatedAt)) ?? 0
        tracks = (try? c.decode([PlaylistPackageTrack].self, forKey: .tracks)) ?? []
    }
}

struct PlaylistPackageProviderData: Decodable, Sendable {
    let localId: String?
    let songmid: String?

    enum CodingKeys: String, CodingKey {
        case localId, songmid
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        localId = try? c.decode(String.self, forKey: .localId)
        songmid = try? c.decode(String.self, forKey: .songmid)
    }
}

struct PlaylistPackageTrack: Decodable, Sendable {
    let key: String?
    let name: String
    let artists: String?
    let album: String?
    let coverUrl: String?
    let durationMs: Int
    let provider: String?
    let providerData: PlaylistPackageProviderData?

    enum CodingKeys: String, CodingKey {
        case key, name, artists, album, coverUrl, durationMs, provider, providerData
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try? c.decode(String.self, forKey: .key)
        name = (try? c.decode(String.self, forKey: .name)) ?? "未知曲目"
        if let text = try? c.decode(String.self, forKey: .artists) {
            artists = text
        } else if let list = try? c.decode([String].self, forKey: .artists) {
            artists = list.joined(separator: " / ")
        } else {
            artists = nil
        }
        album = try? c.decode(String.self, forKey: .album)
        coverUrl = try? c.decode(String.self, forKey: .coverUrl)
        if let value = try? c.decode(Int.self, forKey: .durationMs) {
            durationMs = value
        } else if let value = try? c.decode(Double.self, forKey: .durationMs) {
            durationMs = Int(value)
        } else {
            durationMs = 0
        }
        provider = try? c.decode(String.self, forKey: .provider)
        providerData = try? c.decode(PlaylistPackageProviderData.self, forKey: .providerData)
    }
}

struct LocalPlaylistTrack: Codable, Hashable, Identifiable, Sendable {
    let title: String
    let artists: String
    let album: String
    let durationMs: Int
    let coverURL: String
    let provider: String
    let localId: String
    let qqMid: String
    let key: String

    var id: String {
        if !key.isEmpty { return key }
        return "\(title)|\(artists)|\(album)|\(durationMs)|\(qqMid)"
    }

    var artistList: [String] {
        artists.components(separatedBy: CharacterSet(charactersIn: "/、,&，;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var durationText: String {
        guard durationMs > 0 else { return "" }
        let total = durationMs / 1000
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var sourceShort: String {
        switch localId {
        case "qq": return "QQ"
        case "migu": return "咪咕"
        case "netease": return "网易云"
        case "kuwo": return "酷我"
        default: return localId.isEmpty ? "歌单" : localId
        }
    }
}

struct LocalPlaylist: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var coverURL: String
    var sourceURL: String
    var updatedAt: Date
    var tracks: [LocalPlaylistTrack]
}

enum PlaylistPackageError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum PlaylistPackageLoader {
    private static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    static func isPublicPlaylistLink(_ raw: String) -> Bool {
        guard let url = URL(string: raw), let host = url.host?.lowercased() else { return false }
        return host.contains("music.163.com") || host.contains("163cn.tv") || host.contains("y.qq.com")
    }

    static func download(from raw: String) async throws -> PlaylistPackageEnvelope {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty, let url = URL(string: link),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw PlaylistPackageError.message("歌单包链接格式不正确，需要 http(s) 开头的 JSON 直链")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw PlaylistPackageError.message("下载歌单包失败：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw PlaylistPackageError.message("歌单包服务器没有响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw PlaylistPackageError.message("歌单包下载返回 HTTP \(http.statusCode)")
        }
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("#") || trimmed.hasPrefix("电脑歌单清单") {
                throw PlaylistPackageError.message("这是可读清单（Markdown），不是歌单包。请粘贴 JSON 歌单包直链（下载后能得到 { 开头的 JSON 文件）。")
            }
            if !trimmed.hasPrefix("{") {
                throw PlaylistPackageError.message("这个链接返回的不是 JSON 歌单包，请粘贴电脑导出的 JSON 直链")
            }
        }
        do {
            let envelope = try JSONDecoder().decode(PlaylistPackageEnvelope.self, from: data)
            guard envelope.schema == "misheng.playlists.export" || !envelope.playlists.isEmpty else {
                throw PlaylistPackageError.message("这个 JSON 不是觅声歌单包")
            }
            return envelope
        } catch let error as PlaylistPackageError {
            throw error
        } catch {
            throw PlaylistPackageError.message("下载到的内容不是有效的觅声歌单包")
        }
    }

    static func makeLocalPlaylists(from envelope: PlaylistPackageEnvelope, sourceURL: String) -> [LocalPlaylist] {
        let now = Date()
        return envelope.playlists.enumerated().compactMap { index, item in
            let name = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tracks = item.tracks.compactMap { t -> LocalPlaylistTrack? in
                let title = t.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return nil }
                let provider = t.provider ?? ""
                let localId = (t.providerData?.localId ?? provider.components(separatedBy: ".").last ?? "").lowercased()
                let artists = (t.artists ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return LocalPlaylistTrack(
                    title: title,
                    artists: artists.isEmpty ? "未知艺人" : artists,
                    album: t.album ?? "",
                    durationMs: t.durationMs,
                    coverURL: t.coverUrl ?? "",
                    provider: provider,
                    localId: localId,
                    qqMid: t.providerData?.songmid ?? "",
                    key: t.key ?? ""
                )
            }
            guard !tracks.isEmpty else { return nil }
            let pid = (item.id?.isEmpty == false) ? item.id! : "imported-\(index)-\(name)"
            let updated = item.updatedAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? now
            return LocalPlaylist(
                id: pid,
                name: name.isEmpty ? "歌单 \(index + 1)" : name,
                coverURL: item.coverUrl ?? "",
                sourceURL: sourceURL,
                updatedAt: updated,
                tracks: tracks
            )
        }
    }
}

enum LocalPlaylistStorage {
    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Misheng", isDirectory: true).appendingPathComponent("playlists.json")
    }

    static func load() -> [LocalPlaylist] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([LocalPlaylist].self, from: data)) ?? []
    }

    static func save(_ playlists: [LocalPlaylist]) {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(playlists)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // 本地缓存写入失败不阻塞播放
        }
    }
}

extension Track {
    init(localTrack: LocalPlaylistTrack, index: Int) {
        token = "\(Self.playlistTokenPrefix)\(index)"
        source = localTrack.sourceShort
        sourceLabel = localTrack.sourceShort
        songName = localTrack.title
        singers = localTrack.artists
        album = localTrack.album
        ext = ""
        fileSize = ""
        duration = localTrack.durationText
        coverURL = localTrack.coverURL
        hasLyric = true
        lossless = false
        quality = ""
        qualityLabel = ""
        qqMid = localTrack.qqMid
        providerId = localTrack.localId
        durationMs = localTrack.durationMs
    }
}
