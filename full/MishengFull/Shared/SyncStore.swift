import Foundation
import Combine

// MARK: - 配置与数据模型

struct SyncConfig: Codable, Equatable, Sendable {
    var baseURL: String
    var token: String
    var deviceId: String
    var enabled: Bool
}

struct SyncTombstone: Codable, Equatable, Hashable, Sendable {
    let id: String
    let deletedAt: Double // 毫秒时间戳
}

struct SyncPlaylistDoc: Codable, Equatable, Sendable {
    let id: String
    var name: String
    var coverURL: String
    var sourceURL: String
    var updatedAt: Double // 毫秒时间戳
    var tracks: [LocalPlaylistTrack]
}

struct SyncSnapshot: Codable, Sendable {
    var revision: Int
    var unchanged: Bool?
    var playlists: [SyncPlaylistDoc]
    var tombstones: [SyncTombstone]
    private var serverTimeRaw: String?

    enum CodingKeys: String, CodingKey {
        case revision, unchanged, playlists, tombstones
        case serverTimeRaw = "serverTime"
    }

    var serverTime: Date? {
        guard let raw = serverTimeRaw else { return nil }
        return Self.isoDateFormatter.date(from: raw)
    }

    private static let isoDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

enum SyncError: LocalizedError, Sendable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

// MARK: - 合并引擎（与云端 Worker 同一套规则）

enum SyncMergeEngine {
    /// LWW：updatedAt 大者胜，相等时以远端（服务端）为准；
    /// 墓碑 deletedAt >= playlist.updatedAt → 墓碑胜出，删除该歌单；
    /// 墓碑取 max；playlist.updatedAt > deletedAt → 删除后重建，移除墓碑保留歌单；
    /// 服务端独有条目保留。
    static func merge(
        local: [SyncPlaylistDoc],
        localTombstones: [SyncTombstone],
        remote: [SyncPlaylistDoc],
        remoteTombstones: [SyncTombstone]
    ) -> (playlists: [SyncPlaylistDoc], tombstones: [SyncTombstone]) {
        // 墓碑合并：同一 id 取 deletedAt 较大者
        var tombMap: [String: Double] = [:]
        for tomb in localTombstones {
            tombMap[tomb.id] = max(tombMap[tomb.id] ?? 0, tomb.deletedAt)
        }
        for tomb in remoteTombstones {
            tombMap[tomb.id] = max(tombMap[tomb.id] ?? 0, tomb.deletedAt)
        }

        // 歌单合并：保持本地顺序在前，远端独有追加在后
        var docMap: [String: SyncPlaylistDoc] = [:]
        var orderedIDs: [String] = []
        func remember(_ doc: SyncPlaylistDoc) {
            if docMap[doc.id] == nil { orderedIDs.append(doc.id) }
            docMap[doc.id] = doc
        }
        for doc in local { remember(doc) }
        for remoteDoc in remote {
            if let existing = docMap[remoteDoc.id] {
                // LWW：远端 updatedAt 不小于本地时以远端为准（相等时服务端为准）
                if remoteDoc.updatedAt >= existing.updatedAt {
                    docMap[remoteDoc.id] = remoteDoc
                }
            } else {
                remember(remoteDoc)
            }
        }

        var keepDocs: [SyncPlaylistDoc] = []
        var keepTombstones: [SyncTombstone] = []

        for id in orderedIDs {
            guard let doc = docMap[id] else { continue }
            if let deletedAt = tombMap[id] {
                if doc.updatedAt > deletedAt {
                    // 删除后又重建：保留新歌单，丢弃墓碑
                    keepDocs.append(doc)
                } else {
                    // 墓碑胜出
                    keepTombstones.append(SyncTombstone(id: id, deletedAt: deletedAt))
                }
            } else {
                keepDocs.append(doc)
            }
        }

        // 只有墓碑、歌单已不存在的条目（本地已删除）继续传播墓碑
        for id in tombMap.keys where docMap[id] == nil {
            keepTombstones.append(SyncTombstone(id: id, deletedAt: tombMap[id]!))
        }

        return (keepDocs, keepTombstones)
    }
}

// MARK: - 云端同步存储

@MainActor
final class SyncStore: ObservableObject {
    static let shared = SyncStore()

    @Published var config: SyncConfig {
        didSet { persistConfig() }
    }
    @Published private(set) var tombstones: [SyncTombstone] {
        didSet { persistTombstones() }
    }
    @Published var isSyncing: Bool = false
    @Published var lastSyncAt: Date?
    @Published var lastError: String?
    @Published var lastMessage: String?
    @Published private(set) var serverRevision: Int

    private static let configKey = "misheng.sync.config.v1"
    private static let tombstonesKey = "misheng.sync.tombstones.v1"
    private static let revisionKey = "misheng.sync.revision.v1"

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.configKey),
           let decoded = try? JSONDecoder().decode(SyncConfig.self, from: data) {
            config = decoded
        } else {
            config = SyncConfig(
                baseURL: "",
                token: "",
                deviceId: UUID().uuidString.lowercased(),
                enabled: false
            )
        }
        if let data = defaults.data(forKey: Self.tombstonesKey),
           let decoded = try? JSONDecoder().decode([SyncTombstone].self, from: data) {
            tombstones = decoded
        } else {
            tombstones = []
        }
        serverRevision = defaults.integer(forKey: Self.revisionKey)
    }

    // MARK: - 本地删除记录

    /// 记录本地删除：写入墓碑（deletedAt = 当前毫秒），等待下次同步传播。
    func recordLocalDelete(id: String) {
        let now = Date().timeIntervalSince1970 * 1000
        var map = Dictionary(uniqueKeysWithValues: tombstones.map { ($0.id, $0.deletedAt) })
        map[id] = max(map[id] ?? 0, now)
        tombstones = map.map { SyncTombstone(id: $0.key, deletedAt: $0.value) }
        lastMessage = nil
    }

    /// 清空本地墓碑（同步成功且远端确认后可调用）。
    func clearTombstones() {
        tombstones = []
    }

    // MARK: - 连接测试

    /// GET /health（免鉴权），200 视为连接成功。
    func testConnection() async -> Bool {
        lastError = nil
        lastMessage = nil
        guard let baseURL = normalizedBaseURL() else {
            lastError = "还没有填写同步服务器地址"
            return false
        }
        let url = baseURL.appendingPathComponent("health")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                lastError = "服务器没有返回有效响应"
                return false
            }
            guard (200..<300).contains(http.statusCode) else {
                lastError = Self.readableError(statusCode: http.statusCode, body: data)
                return false
            }
            lastMessage = "连接成功（HTTP \(http.statusCode)）"
            return true
        } catch {
            lastError = Self.networkErrorText(error)
            return false
        }
    }

    // MARK: - 同步流程

    /// GET 远端快照 → 本地 LWW 合并校验 → PUT 本地变更 → 应用返回的全量快照。
    /// 返回合并后的本地歌单列表，由调用方（视图）写回 library。
    func sync(localPlaylists: [LocalPlaylist]) async throws -> [LocalPlaylist] {
        lastError = nil
        lastMessage = nil
        guard !isSyncing else { throw SyncError.message("正在同步中，请稍候") }

        guard let baseURL = normalizedBaseURL() else {
            lastError = "还没有填写同步服务器地址"
            throw SyncError.message(lastError!)
        }
        let token = config.token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            lastError = "还没有填写同步 Token"
            throw SyncError.message(lastError!)
        }

        isSyncing = true
        defer { isSyncing = false }

        let localDocs = localPlaylists.map(SyncPlaylistDoc.init(local:))
        let localTombstones = tombstones

        // 1. GET 远端快照（带 since revision 便于服务端判断是否 unchanged）；
        // 响应先做合法性校验，合并以 PUT 返回的全量快照为准（按契约始终 PUT 本地变更）。
        do {
            var components = URLComponents(url: baseURL.appendingPathComponent("v1/playlists"), resolvingAgainstBaseURL: false)
            if serverRevision > 0 {
                components?.queryItems = [URLQueryItem(name: "since", value: "\(serverRevision)")]
            }
            guard let url = components?.url else {
                throw SyncError.message("同步服务器地址格式不正确")
            }
            var request = Self.authorizedRequest(url: url, method: "GET", token: token)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SyncError.message("服务器没有返回有效响应")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw SyncError.message(Self.readableError(statusCode: http.statusCode, body: data))
            }
            do {
                _ = try JSONDecoder().decode(SyncSnapshot.self, from: data)
            } catch {
                throw SyncError.message("服务器返回的同步数据无法解析：\(error.localizedDescription)")
            }
        } catch let error as SyncError {
            lastError = error.errorDescription
            throw error
        } catch {
            let text = Self.networkErrorText(error)
            lastError = text
            throw SyncError.message(text)
        }

        // 2. PUT 本地变更（服务端按 LWW + 墓碑优先合并，返回全量快照）
        let putSnapshot: SyncSnapshot
        do {
            let putBody = SyncPutRequest(
                baseRevision: serverRevision,
                deviceId: config.deviceId,
                playlists: localDocs,
                tombstones: localTombstones
            )
            let bodyData = try JSONEncoder().encode(putBody)
            let url = baseURL.appendingPathComponent("v1/playlists")
            var request = Self.authorizedRequest(url: url, method: "PUT", token: token)
            request.httpBody = bodyData
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SyncError.message("服务器没有返回有效响应")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw SyncError.message(Self.readableError(statusCode: http.statusCode, body: data))
            }
            do {
                putSnapshot = try JSONDecoder().decode(SyncSnapshot.self, from: data)
            } catch {
                throw SyncError.message("服务器返回的合并结果无法解析：\(error.localizedDescription)")
            }
        } catch let error as SyncError {
            lastError = error.errorDescription
            throw error
        } catch {
            let text = Self.networkErrorText(error)
            lastError = text
            throw SyncError.message(text)
        }

        // 3. 本地再做一次同规则合并校验，保证幂等收敛
        let merged = SyncMergeEngine.merge(
            local: localDocs,
            localTombstones: localTombstones,
            remote: putSnapshot.playlists,
            remoteTombstones: putSnapshot.tombstones
        )

        // 4. 应用快照
        serverRevision = putSnapshot.revision
        tombstones = merged.tombstones
        lastSyncAt = Date()
        lastMessage = "同步完成：\(merged.playlists.count) 个歌单"
        persistRevision()

        return merged.playlists.map(LocalPlaylist.init(doc:))
    }

    // MARK: - 请求构造

    private static func authorizedRequest(url: URL, method: String, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func normalizedBaseURL() -> URL? {
        let raw = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let trimmed = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    // MARK: - 错误映射

    private static func readableError(statusCode: Int, body: Data?) -> String {
        let bodyError = Self.extractError(body: body)
        switch statusCode {
        case 401:
            return "鉴权失败（401）：同步 Token 不正确或已过期，请检查后重试"
        case 403:
            return "没有权限（403）：当前 Token 或设备未被服务器允许"
        case 400:
            return "请求被服务器拒绝（400）：\(bodyError ?? "请求格式不正确")"
        case 404:
            return "接口不存在（404）：请检查服务器地址与部署的同步服务版本"
        case 405:
            return "请求方法不支持（405）：请检查云端 Worker 部署"
        case 413:
            return "上传内容过大（413）：歌单数量超出服务器限制"
        case 500:
            return "服务器内部错误（500），请稍后重试"
        case 502, 503, 504:
            return "同步服务暂时不可用（\(statusCode)），请稍后重试"
        default:
            if let bodyError {
                return "服务器返回 HTTP \(statusCode)：\(bodyError)"
            }
            return "服务器返回 HTTP \(statusCode)"
        }
    }

    private static func extractError(body: Data?) -> String? {
        guard let body, !body.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let message = json["error"] as? String,
              !message.isEmpty else {
            return nil
        }
        return message
    }

    private static func networkErrorText(_ error: Error) -> String {
        let nsError = error as NSError
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet:
            return "当前网络不可用，请检查网络连接"
        case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost:
            return "无法连接到同步服务器，请检查地址是否正确"
        case NSURLErrorTimedOut:
            return "连接同步服务器超时，请稍后重试"
        case NSURLErrorCancelled:
            return "同步请求已取消"
        default:
            return "网络请求失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 持久化

    private func persistConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }
    }

    private func persistTombstones() {
        if let data = try? JSONEncoder().encode(tombstones) {
            UserDefaults.standard.set(data, forKey: Self.tombstonesKey)
        }
    }

    private func persistRevision() {
        UserDefaults.standard.set(serverRevision, forKey: Self.revisionKey)
    }
}

// MARK: - 请求体与双向转换

private struct SyncPutRequest: Encodable {
    let baseRevision: Int?
    let deviceId: String
    let playlists: [SyncPlaylistDoc]
    let tombstones: [SyncTombstone]
}

extension SyncPlaylistDoc {
    init(local playlist: LocalPlaylist) {
        self.init(
            id: playlist.id,
            name: playlist.name,
            coverURL: playlist.coverURL,
            sourceURL: playlist.sourceURL,
            updatedAt: playlist.updatedAt.timeIntervalSince1970 * 1000,
            tracks: playlist.tracks
        )
    }
}

extension LocalPlaylist {
    init(doc: SyncPlaylistDoc) {
        self.init(
            id: doc.id,
            name: doc.name,
            coverURL: doc.coverURL,
            sourceURL: doc.sourceURL,
            updatedAt: Date(timeIntervalSince1970: doc.updatedAt / 1000),
            tracks: doc.tracks
        )
    }
}
