import Foundation

// MARK: - 健康记录

struct SourceHealthRecord: Codable, Equatable, Sendable {
    var source: String
    var successCount: Int
    var failureCount: Int
    var consecutiveFailures: Int
    var lastSuccessAt: Date?
    var lastFailureAt: Date?
    var lastError: String?
    var lastLatencyMs: Int?
    var avgLatencyMs: Int?

    init(source: String) {
        self.source = source
        self.successCount = 0
        self.failureCount = 0
        self.consecutiveFailures = 0
        self.lastSuccessAt = nil
        self.lastFailureAt = nil
        self.lastError = nil
        self.lastLatencyMs = nil
        self.avgLatencyMs = nil
    }
}

enum SourceHealthStatus: String, Sendable {
    case healthy
    case degraded
    case down
    case unknown
}

// MARK: - 音源健康与优先级中心

/// 线程安全（NSLock），任意线程可调；priority 与 health 通过 UserDefaults 持久化。
/// `recordSearch` 与 `recordResolve` 共用同一记录（source 为 client id）。
final class SourceHealthCenter: @unchecked Sendable {

    static let shared: SourceHealthCenter = SourceHealthCenter()

    static let didChangeNotification = Notification.Name("misheng.sourceHealth.didChange")

    static let defaultPriorityOrder: [String] = [
        "QQMusicClient",
        "MiguMusicClient",
        "KuwoMusicClient",
        "NeteaseMusicClient",
    ]

    private static let priorityKey = "misheng.source.priority.v1"
    private static let healthKey = "misheng.source.health.v1"

    private let lock = NSLock()
    private let defaults: UserDefaults
    private var priority: [String]
    private var records: [String: SourceHealthRecord]

    private init() {
        self.defaults = .standard
        if let savedPriority = defaults.array(forKey: Self.priorityKey) as? [String] {
            self.priority = Self.normalizeOrder(savedPriority)
        } else {
            self.priority = Self.defaultPriorityOrder
        }
        if let healthData = defaults.data(forKey: Self.healthKey),
           let decoded = try? JSONDecoder().decode([String: SourceHealthRecord].self, from: healthData) {
            self.records = decoded
        } else {
            self.records = [:]
        }
    }

    // MARK: - 优先级

    /// 始终返回 4 个 client id 的完整排列：已保存顺序优先，缺失的补到末尾。
    func priorityOrder() -> [String] {
        lock.lock(); defer { lock.unlock() }
        return priority
    }

    func setPriorityOrder(_ order: [String]) {
        lock.lock()
        priority = Self.normalizeOrder(order)
        lock.unlock()
        savePriority()
        postChange()
    }

    /// 上移 / 下移一个音源；已在边界则顺序不变。返回新顺序。
    @discardableResult
    func moveSource(_ source: String, up: Bool) -> [String] {
        lock.lock()
        var current = priority
        guard let index = current.firstIndex(of: source) else {
            lock.unlock()
            return current
        }
        let target = up ? index - 1 : index + 1
        guard target >= 0, target < current.count else {
            lock.unlock()
            return current
        }
        current.swapAt(index, target)
        priority = current
        lock.unlock()
        savePriority()
        postChange()
        return priority
    }

    // MARK: - 记录写入

    /// 搜索结果：error == nil 视为成功，否则失败。
    func recordSearch(source: String, latencyMs: Int, error: String?) {
        recordInternal(source: source, success: error == nil, latencyMs: latencyMs, error: error)
    }

    /// 解析结果：success 显式传入；与 recordSearch 共用同一记录。
    func recordResolve(source: String, success: Bool, latencyMs: Int, error: String?) {
        recordInternal(source: source, success: success, latencyMs: latencyMs, error: error)
    }

    private func recordInternal(source: String, success: Bool, latencyMs: Int, error: String?) {
        lock.lock()
        var record = records[source] ?? SourceHealthRecord(source: source)
        let now = Date()
        if success {
            record.consecutiveFailures = 0
            record.successCount += 1
            record.lastSuccessAt = now
            record.lastError = nil
            record.lastLatencyMs = latencyMs
            if let oldAvg = record.avgLatencyMs {
                // 滑动平均：(旧均值 + 新值) / 2，四舍五入（非负整数）
                record.avgLatencyMs = (oldAvg + latencyMs + 1) / 2
            } else {
                record.avgLatencyMs = latencyMs
            }
        } else {
            record.consecutiveFailures += 1
            record.failureCount += 1
            record.lastFailureAt = now
            record.lastError = error ?? "未知错误"
            record.lastLatencyMs = latencyMs
        }
        records[source] = record
        lock.unlock()
        saveHealth()
        postChange()
    }

    // MARK: - 读取

    /// 不存在返回默认记录（不写入持久化）。
    func record(for source: String) -> SourceHealthRecord {
        lock.lock(); defer { lock.unlock() }
        return records[source] ?? SourceHealthRecord(source: source)
    }

    func snapshot() -> [String: SourceHealthRecord] {
        lock.lock(); defer { lock.unlock() }
        return records
    }

    /// consecutiveFailures >= 3 → down；1...2 → degraded；从未记录 → unknown；其余 healthy。
    func status(for source: String) -> SourceHealthStatus {
        lock.lock(); defer { lock.unlock() }
        guard let record = records[source], record.successCount + record.failureCount > 0 else {
            return .unknown
        }
        switch record.consecutiveFailures {
        case 3...: return .down
        case 1...2: return .degraded
        default: return .healthy
        }
    }

    // MARK: - 重置

    /// 只清健康统计，不动 priority。
    func resetHealth() {
        lock.lock()
        records = [:]
        lock.unlock()
        saveHealth()
        postChange()
    }

    // MARK: - 私有持久化与通知

    private static func normalizeOrder(_ order: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for id in order where defaultPriorityOrder.contains(id) {
            if !seen.contains(id) {
                seen.insert(id)
                result.append(id)
            }
        }
        for id in defaultPriorityOrder where !seen.contains(id) {
            result.append(id)
        }
        return result
    }

    private func savePriority() {
        lock.lock()
        let order = priority
        lock.unlock()
        defaults.set(order, forKey: Self.priorityKey)
    }

    private func saveHealth() {
        lock.lock()
        let snapshot = records
        lock.unlock()
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.healthKey)
        }
    }

    private func postChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
