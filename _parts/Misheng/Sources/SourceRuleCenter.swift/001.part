import Foundation
import Combine

// MARK: - 规则包模型

/// 单条 QQ 解析规则：urlTemplate 中的 `{mid}` 占位符在解析时替换为 QQ songmid。
/// 规则接口返回的 JSON 需含 music_url / url / song_play_url_hq / song_play_url_sq /
/// song_play_url 之一（由 LocalBackend 读取）。
struct QQResolverRule: Codable, Equatable, Sendable {
    var name: String
    var urlTemplate: String
    var enabled: Bool?
}

/// 规则包结构。schema 固定为 "misheng.source.rules"。
struct SourceRuleBundle: Codable, Equatable, Sendable {
    var schema: String
    var version: Int
    var updatedAt: String?
    var notes: String?
    var qqResolvers: [QQResolverRule]?
    var sourceOrder: [String]?
}

// MARK: - 持久化存储（线程安全）

/// 内置默认 QQ 解析模板（仅作文档/参考；apikey 等敏感参数不进规则包，
/// 仍由 LocalBackend 内置）：
///  - https://api.xunhuisi.store/API/QQMusic/Song.php?mid={mid}&type=json
///  - https://cyapi.top/API/qq_music.php?type=json&mid={mid}&quality=lossless
/// 规则包为空时，LocalBackend 自动回退到上述内置链路。
final class SourceRuleStore: @unchecked Sendable {
    static let shared = SourceRuleStore()
    static let didChangeNotification = Notification.Name("misheng.sourceRules.didChange")

    private static let schemaName = "misheng.source.rules"
    private static let historyLimit = 5

    private let lock = NSLock()
    private let directory: URL
    private let activeURL: URL
    private let historyURL: URL

    private var _active: SourceRuleBundle?
    private var _history: [SourceRuleBundle] = []

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        directory = base
            .appendingPathComponent("Misheng", isDirectory: true)
            .appendingPathComponent("SourceRules", isDirectory: true)
        activeURL = directory.appendingPathComponent("active.json")
        historyURL = directory.appendingPathComponent("history.json")
        loadLocked()
    }

    // MARK: 校验

    /// 返回中文校验失败原因；通过则返回 nil。Foundation-only，便于离线测试。
    static func validate(_ bundle: SourceRuleBundle) -> String? {
        guard bundle.schema == schemaName else {
            return "规则包格式不正确（schema 应为 \(schemaName)）"
        }
        guard bundle.version > 0 else {
            return "规则包版本号必须大于 0"
        }
        let rules = bundle.qqResolvers ?? []
        for rule in rules {
            let label = rule.name.isEmpty ? "未命名" : rule.name
            guard rule.urlTemplate.contains("http") else {
                return "规则「\(label)」地址缺少 http 前缀"
            }
            guard rule.urlTemplate.contains("{mid}") else {
                return "规则「\(label)」地址缺少 {mid} 占位符"
            }
        }
        return nil
    }

    // MARK: 读取

    func activeBundle() -> SourceRuleBundle? {
        lock.lock(); defer { lock.unlock() }
        return _active
    }

    /// 最近 5 个历史版本（当前 active 之前用过的），最新在前。
    func history() -> [SourceRuleBundle] {
        lock.lock(); defer { lock.unlock() }
        return _history
    }

    /// active bundle 中 `enabled != false` 的解析模板；无 active 返回 []。
    func qqResolverTemplates() -> [String] {
        lock.lock(); defer { lock.unlock() }
        guard let rules = _active?.qqResolvers else { return [] }
        return rules
            .filter { $0.enabled != false }
            .map { $0.urlTemplate }
    }

    // MARK: 写入

    /// 校验通过后写入 active；旧 active 推入 history（最多保留 5 个）。
    func save(_ bundle: SourceRuleBundle) {
        lock.lock(); defer { lock.unlock() }
        guard Self.validate(bundle) == nil else { return }
        if let old = _active {
            _history.insert(old, at: 0)
            if _history.count > Self.historyLimit {
                _history = Array(_history.prefix(Self.historyLimit))
            }
        }
        _active = bundle
        persistLocked()
        notifyLocked()
    }

    /// 回滚到上一历史版本（消费历史首项；被替换的当前版本不再回插历史）。无历史返回 false。
    @discardableResult
    func rollback() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !_history.isEmpty else { return false }
        let previous = _history.removeFirst()
        _active = previous
        persistLocked()
        notifyLocked()
        return true
    }

    /// 清空 active（回退到内置规则）；历史记录保留。
    func reset() {
        lock.lock(); defer { lock.unlock() }
        _active = nil
        persistLocked()
        notifyLocked()
    }

    // MARK: 私有持久化

    private func loadLocked() {
        if let data = try? Data(contentsOf: activeURL) {
            _active = try? JSONDecoder().decode(SourceRuleBundle.self, from: data)
        }
        if let data = try? Data(contentsOf: historyURL) {
            _history = (try? JSONDecoder().decode([SourceRuleBundle].self, from: data)) ?? []
        }
    }

    private func persistLocked() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let active = _active {
                let data = try JSONEncoder().encode(active)
                try data.write(to: activeURL, options: .atomic)
            } else if FileManager.default.fileExists(atPath: activeURL.path) {
                try FileManager.default.removeItem(at: activeURL)
            }
            let historyData = try JSONEncoder().encode(_history)
            try historyData.write(to: historyURL, options: .atomic)
        } catch {
            // 本地规则缓存写入失败不阻塞播放，下次启动再试。
        }
    }

    private func notifyLocked() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}

// MARK: - UI 包装（MainActor ObservableObject）

@MainActor
final class SourceRuleCenter: ObservableObject {
    static let shared = SourceRuleCenter()

    @Published private(set) var activeVersion: Int = 0
    @Published private(set) var activeBundle: SourceRuleBundle?
    @Published private(set) var history: [SourceRuleBundle] = []
    @Published var lastError: String?
    @Published var lastMessage: String?

    private init() {
        reload()
    }

    /// 从 http(s) 地址、file:// 或本地路径下载规则包 JSON 并启用。
    func importBundle(from urlString: String) async -> Bool {
        lastError = nil
        lastMessage = nil
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = "请填写规则包地址或本地文件路径"
            return false
        }
        guard let data = await downloadData(from: trimmed) else { return false }
        return importBundle(data: data)
    }

    /// 解析并校验规则包 Data；成功写入并启用，失败设置 lastError 并返回 false。
    func importBundle(data: Data) -> Bool {
        lastError = nil
        lastMessage = nil
        do {
            let bundle = try JSONDecoder().decode(SourceRuleBundle.self, from: data)
            if let reason = SourceRuleStore.validate(bundle) {
                lastError = reason
                return false
            }
            SourceRuleStore.shared.save(bundle)
            reload()
            lastMessage = "已启用规则 v\(bundle.version)"
            return true
        } catch {
            lastError = "规则包 JSON 解析失败：\(error.localizedDescription)"
            return false
        }
    }

    /// 回滚到上一版本。
    @discardableResult
    func rollback() -> Bool {
        lastError = nil
        lastMessage = nil
        let ok = SourceRuleStore.shared.rollback()
        reload()
        if ok {
            lastMessage = "已回滚到上一版本"
        } else {
            lastError = "没有可回滚的历史版本"
        }
        return ok
    }

    /// 恢复内置规则（清空自定义 active）。
    func resetToBuiltin() {
        lastError = nil
        lastMessage = nil
        SourceRuleStore.shared.reset()
        reload()
        lastMessage = "已恢复内置规则"
    }

    // MARK: - 私有

    private func reload() {
        activeBundle = SourceRuleStore.shared.activeBundle()
        activeVersion = activeBundle?.version ?? 0
        history = SourceRuleStore.shared.history()
    }

    private func downloadData(from raw: String) async -> Data? {
        let url: URL?
        if raw.hasPrefix("file://") {
            url = URL(string: raw)
        } else if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            url = URL(string: raw)
        } else {
            url = URL(fileURLWithPath: raw)
        }
        guard let url else {
            lastError = "地址无效"
            return nil
        }

        do {
            if url.isFileURL {
                return try Data(contentsOf: url)
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                guard http.statusCode == 200 else {
                    lastError = "下载失败：服务器返回 \(http.statusCode)"
                    return nil
                }
            }
            return data
        } catch {
            lastError = "下载失败：\(error.localizedDescription)"
            return nil
        }
    }
}
