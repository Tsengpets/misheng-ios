import Foundation
import Combine

// MARK: - 登录状态

enum QQLoginState: Equatable, Sendable {
    case idle
    case waitingScan
    case scanned
    case confirmed
    case expired
    case failed(String)
}

// MARK: - 日推曲目与归档

struct QQDailySong: Codable, Hashable, Sendable {
    let title: String
    let artists: String
    let album: String
    let durationMs: Int
    let coverURL: String
    let qqMid: String

    var id: String {
        qqMid.isEmpty ? "\(title)|\(artists)" : qqMid
    }

    enum CodingKeys: String, CodingKey {
        case title, artists, album, durationMs, coverURL, qqMid
    }
}

struct QQDailyArchive: Codable, Identifiable, Hashable, Sendable {
    let date: String          // "YYYY-MM-DD"
    var title: String         // "日推 YYYY-MM-DD"
    var tracks: [QQDailySong]
    var updatedAt: Date

    var id: String { date }
}

// MARK: - 内部错误

enum QQDailyError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

// MARK: - QQ 日推服务

/// QQ 扫码登录 + 今日私享（日推）归档服务。
///
/// 网络链路（基于公开协议，已在 vm 上用 curl 实测可达部分；扫码确认后的音乐 Cookie
/// 落地与真实日推列表需真机验证，详见交付报告）：
/// 1. `xui.ptlogin2.qq.com/cgi-bin/xlogin` 先拿 `pt_login_sig` 等风控 Cookie；
/// 2. `ssl.ptlogin2.qq.com/ptqrshow` 拿二维码 PNG 与 `qrsig` Cookie；
/// 3. `ssl.ptlogin2.qq.com/ptqrlogin` 轮询，`ptuiCB` 回调状态：
///    0/66 等待扫码，1/67 已扫码待确认，2/68 确认成功（回调 URL 跳转拿登录态），3/69 二维码失效；
/// 4. 登录态 Cookie 写入 `HTTPCookieStorage.shared`；
/// 5. 今日私享：GET `c.y.qq.com/node/musicmac/v6/index.html` 解析「今日私享」rid，
///    再调 `fcg_ucc_getcdinfo_byids_cp.fcg` 拉曲目列表，保留 songmid/name/singer/album/interval/albummid。
@MainActor final class QQDailyService: ObservableObject {

    static let shared = QQDailyService()

    @Published var isLoggedIn = false
    @Published var nickname = ""
    @Published var loginState: QQLoginState = .idle
    @Published var qrImageData: Data?
    @Published var archives: [QQDailyArchive] = []
    @Published var isSyncing = false
    @Published var lastError: String?
    @Published var lastSyncedDate: String?
    @Published var hasManualCookie = false

    private let session: URLSession
    private var pollTask: Task<Void, Never>?
    private var qrsig: String?

    private static let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36"

    private static let defaultsUin = "misheng.daily.qq.uin"
    private static let defaultsNickname = "misheng.daily.qq.nickname"
    private static let defaultsManualCookie = "misheng.daily.qq.manualCookie"

    // 视为登录态的关键 Cookie（QQ 网页/音乐侧）
    private static let loginCookieNames = ["uin", "p_uin", "qqmusic_key", "qm_keystates", "skey", "p_skey"]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpAdditionalHeaders = ["Accept-Language": "zh-CN,zh;q=0.9"]
        session = URLSession(configuration: config)

        archives = Self.loadArchives().sorted { $0.date > $1.date }
        nickname = UserDefaults.standard.string(forKey: Self.defaultsNickname) ?? ""
        hasManualCookie = UserDefaults.standard.bool(forKey: Self.defaultsManualCookie)
        refreshLoginState()
    }

    // MARK: - 聚合汇总

    /// 跨日期去重汇总：日期倒序，qqMid 非空用 qqMid，否则 `title|artists`。
    var aggregateArchive: QQDailyArchive? {
        guard !archives.isEmpty else { return nil }
        var seen = Set<String>()
        var merged: [QQDailySong] = []
        for archive in archives.sorted(by: { $0.date > $1.date }) {
            for song in archive.tracks {
                let key = song.qqMid.isEmpty ? "\(song.title)|\(song.artists)" : song.qqMid
                if seen.contains(key) { continue }
                seen.insert(key)
                merged.append(song)
            }
        }
        guard !merged.isEmpty else { return nil }
        return QQDailyArchive(date: Self.todayString(), title: "日推汇总", tracks: merged, updatedAt: Date())
    }

    // MARK: - 扫码登录

    func startQRLogin() {
        pollTask?.cancel()
        pollTask = nil
        qrsig = nil
        lastError = nil
        Task { await refreshQRImage() }
    }

    func refreshQRImage() async {
        lastError = nil
        loginState = .waitingScan
        do {
            // 1. xlogin 拿 pt_login_sig 等风控 Cookie（缺失会导致 ptqrlogin 403）
            guard let xlogin = Self.makeURL("https://xui.ptlogin2.qq.com/cgi-bin/xlogin", [
                ("appid", "716027609"),
                ("daid", "383"),
                ("style", "33"),
                ("login_text", "授权并登录"),
                ("hide_title_bar", "1"),
                ("hide_border", "1"),
                ("target", "self"),
                ("s_url", "https://graph.qq.com/oauth2.0/login_jump"),
                ("pt_3rd_aid", "100497308")
            ]) else {
                throw QQDailyError.message("登录页地址无效")
            }
            _ = try await fetchText(xlogin, headers: baseHeaders())

            // 2. ptqrshow 拿二维码 PNG
            guard let qrURL = Self.makeURL("https://ssl.ptlogin2.qq.com/ptqrshow", [
                ("appid", "716027609"),
                ("e", "2"), ("l", "M"), ("s", "3"), ("d", "72"), ("v", "4"),
                ("t", String(Double(Date().timeIntervalSince1970))),
                ("daid", "383"),
                ("pt_3rd_aid", "100497308")
            ]) else {
                throw QQDailyError.message("二维码地址无效")
            }
            let data = try await fetchData(url: qrURL, headers: baseHeaders())
            let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
            guard data.count > pngSignature.count,
                  zip(data.prefix(pngSignature.count), pngSignature).allSatisfy({ $0 == $1 }) else {
                throw QQDailyError.message("二维码服务返回异常")
            }
            qrImageData = data
            qrsig = cookie(named: "qrsig")
            startPolling()
        } catch {
            loginState = .failed(Self.message(for: error))
            lastError = Self.message(for: error)
        }
    }

    func cancelQRLogin() {
        pollTask?.cancel()
        pollTask = nil
        qrsig = nil
        if case .waitingScan = loginState { loginState = .idle }
        if case .scanned = loginState { loginState = .idle }
        qrImageData = nil
    }

    func logout() {
        pollTask?.cancel()
        pollTask = nil
        clearQQCookies()
        UserDefaults.standard.removeObject(forKey: Self.defaultsUin)
        UserDefaults.standard.removeObject(forKey: Self.defaultsNickname)
        UserDefaults.standard.set(false, forKey: Self.defaultsManualCookie)
        nickname = ""
        hasManualCookie = false
        isLoggedIn = false
        loginState = .idle
        qrImageData = nil
        qrsig = nil
    }

    // MARK: - 手动 Cookie 兜底

    /// 用户从浏览器粘贴整段 Cookie（`name=value; name2=value2`）兜底登录。
    func setManualCookie(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = "Cookie 为空"
            return
        }
        var parsed = 0
        for pair in trimmed.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }
            setCookie(name: name, value: value)
            parsed += 1
        }
        guard parsed > 0 else {
            lastError = "未能解析出 Cookie（应为 name=value; name2=value2 格式）"
            return
        }
        refreshLoginState()
        if isLoggedIn {
            hasManualCookie = true
            UserDefaults.standard.set(true, forKey: Self.defaultsManualCookie)
            if let uin = cookie(named: "uin") ?? cookie(named: "p_uin") {
                UserDefaults.standard.set(uin, forKey: Self.defaultsUin)
            }
            lastError = nil
        } else {
            lastError = "Cookie 中未检测到有效登录态（缺少 uin/qqmusic_key/qm_keystates 等）"
        }
    }

    // MARK: - 同步今日私享

    func syncToday() async {
        guard isLoggedIn else {
            lastError = "未登录或登录已过期，请重新扫码或粘贴 Cookie"
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        lastError = nil
        do {
            let rid = try await fetchTodayRid()
            let songs = try await fetchPlaylistSongs(disstid: rid)
            guard !songs.isEmpty else {
                throw QQDailyError.message("今日私享歌单里没有可读取的曲目")
            }
            let date = Self.todayString()
            archives.removeAll { $0.date == date }
            archives.append(QQDailyArchive(date: date, title: "日推 \(date)", tracks: songs, updatedAt: Date()))
            archives.sort { $0.date > $1.date }
            Self.saveArchives(archives)
            lastSyncedDate = date
        } catch {
            lastError = Self.message(for: error)
        }
    }

    // MARK: - 归档 JSON 导入兜底

    /// 支持：完整归档 `{date,title,tracks:[...]}`、歌曲数组 `[{...}]`、`{date,tracks:[...]}`。
    @discardableResult
    func importArchiveJSON(_ data: Data) async -> Bool {
        lastError = nil
        do {
            if let archive = try? JSONDecoder().decode(QQDailyArchive.self, from: data) {
                upsertArchive(
                    date: archive.date.isEmpty ? Self.todayString() : archive.date,
                    title: archive.title,
                    tracks: archive.tracks
                )
                return true
            }
            if let songs = try? JSONDecoder().decode([QQDailySong].self, from: data) {
                let date = Self.todayString()
                upsertArchive(date: date, title: "日推 \(date)", tracks: songs)
                return true
            }
            let obj = try JSONSerialization.jsonObject(with: data)
            if let dict = obj as? [String: Any], let trackAny = dict["tracks"] {
                let trackData = try JSONSerialization.data(withJSONObject: trackAny)
                let songs = try JSONDecoder().decode([QQDailySong].self, from: trackData)
                let date = Self.str(dict["date"]).isEmpty ? Self.todayString() : Self.str(dict["date"])
                let title = Self.str(dict["title"]).isEmpty ? "日推 \(date)" : Self.str(dict["title"])
                upsertArchive(date: date, title: title, tracks: songs)
                return true
            }
            throw QQDailyError.message("JSON 结构不支持")
        } catch {
            lastError = Self.message(for: error)
            return false
        }
    }

    private func upsertArchive(date: String, title: String, tracks: [QQDailySong]) {
        let finalTitle = title.isEmpty ? "日推 \(date)" : title
        archives.removeAll { $0.date == date }
        archives.append(QQDailyArchive(date: date, title: finalTitle, tracks: tracks, updatedAt: Date()))
        archives.sort { $0.date > $1.date }
        Self.saveArchives(archives)
    }

    // MARK: - 轮询

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self else { return }
            var ticks = 0
            while !Task.isCancelled {
                ticks += 1
                await self.pollOnce()
                if Task.isCancelled { break }
                // 二维码约 10 分钟有效期，兜底 300 次 × 2 秒
                if ticks > 300 { break }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func pollOnce() async {
        guard let qrsig = qrsig, !Task.isCancelled else { return }
        let ptqrtoken = Self.hash33(qrsig)
        let loginSig = cookie(named: "pt_login_sig") ?? ""
        guard let url = Self.makeURL("https://ssl.ptlogin2.qq.com/ptqrlogin", [
            ("u1", "https://graph.qq.com/oauth2.0/login_jump"),
            ("ptqrtoken", "\(ptqrtoken)"),
            ("ptredirect", "0"),
            ("h", "1"), ("t", "1"), ("g", "1"),
            ("from_ui", "1"),
            ("ptlang", "2052"),
            ("action", "0-0-\(Int(Date().timeIntervalSince1970 * 1000))"),
            ("js_ver", "20102616"),
            ("js_type", "1"),
            ("login_sig", loginSig),
            ("pt_uistyle", "40"),
            ("aid", "716027609"),
            ("daid", "383"),
            ("pt_3rd_aid", "100497308"),
            ("has_onekey", "1")
        ]) else { return }
        do {
            let text = try await fetchText(url, headers: baseHeaders())
            applyPollResult(text: text)
        } catch {
            // 单次网络抖动不打断轮询，仅记录错误
            lastError = Self.message(for: error)
        }
    }

    private func applyPollResult(text: String) {
        let pattern = "ptuiCB\\(\\s*'([^']*)'\\s*,\\s*'[^']*'\\s*,\\s*'([^']*)'\\s*,\\s*'[^']*'\\s*,\\s*'([^']*)'\\s*,\\s*'([^']*)'\\s*\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return }
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return }
        func group(_ index: Int) -> String {
            guard let r = Range(match.range(at: index), in: text) else { return "" }
            return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let status = group(1)
        let callbackURL = group(2)
        let callbackNick = group(3)
        let message = group(4)

        switch status {
        case "0", "66":
            loginState = .waitingScan
        case "1", "67":
            loginState = .scanned
        case "2", "68":
            Task { await finishConfirmed(callbackURL: callbackURL, nickname: callbackNick) }
        case "3", "69":
            loginState = .expired
            qrImageData = nil
            qrsig = nil
        default:
            if message.contains("失效") || message.contains("过期") {
                loginState = .expired
                qrImageData = nil
                qrsig = nil
            } else if !message.isEmpty {
                loginState = .failed(message)
            }
        }
    }

    private func finishConfirmed(callbackURL: String, nickname: String) async {
        guard callbackURL.hasPrefix("http"), let url = URL(string: callbackURL) else {
            loginState = .failed("登录回调地址缺失")
            return
        }
        do {
            _ = try await fetchText(url, headers: baseHeaders())
            // 触发音乐侧会话 Cookie 落地（该步骤未在真机验证）
            if let musicHome = URL(string: "https://y.qq.com/") {
                _ = try? await fetchText(musicHome, headers: baseHeaders())
            }
            refreshLoginState()
            guard isLoggedIn else {
                loginState = .failed("登录成功但未检测到音乐登录 Cookie")
                return
            }
            if !nickname.isEmpty {
                self.nickname = nickname
                UserDefaults.standard.set(nickname, forKey: Self.defaultsNickname)
            }
            if let uin = cookie(named: "uin") ?? cookie(named: "p_uin") {
                UserDefaults.standard.set(uin, forKey: Self.defaultsUin)
            }
            hasManualCookie = false
            UserDefaults.standard.set(false, forKey: Self.defaultsManualCookie)
            loginState = .confirmed
            qrImageData = nil
            qrsig = nil
            pollTask?.cancel()
            pollTask = nil
        } catch {
            loginState = .failed(Self.message(for: error))
            lastError = Self.message(for: error)
        }
    }

    // MARK: - 今日私享抓取

    private func fetchTodayRid() async throws -> String {
        guard let url = URL(string: "https://c.y.qq.com/node/musicmac/v6/index.html") else {
            throw QQDailyError.message("首页地址无效")
        }
        let text = try await fetchText(url, headers: baseHeaders(), timeout: 20)
        guard let rid = Self.parseTodayRid(html: text) else {
            throw QQDailyError.message("未找到「今日私享」歌单（可能未登录或页面结构已变化）")
        }
        return rid
    }

    private func fetchPlaylistSongs(disstid: String) async throws -> [QQDailySong] {
        guard let url = Self.makeURL("https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg", [
            ("type", "1"),
            ("utf8", "1"),
            ("disstid", disstid),
            ("loginUin", "0"),
            ("hostUin", "0"),
            ("format", "json"),
            ("inCharset", "utf-8"),
            ("outCharset", "utf-8"),
            ("notice", "0"),
            ("platform", "yqq.json"),
            ("needNewCode", "0")
        ]) else {
            throw QQDailyError.message("歌单地址无效")
        }
        let data = try await fetchData(url: url, headers: baseHeaders(), timeout: 20)
        let obj = try Self.jsonObject(data)
        let cdlist = obj["cdlist"] as? [[String: Any]] ?? []
        guard let cd = cdlist.first else {
            let code = Self.intValue(obj["code"])
            throw QQDailyError.message(code == 10 ? "歌单不存在或未公开" : "QQ 歌单返回异常（code=\(code)）")
        }
        let list = cd["songlist"] as? [[String: Any]] ?? []
        var songs: [QQDailySong] = []
        for item in list {
            let mid = Self.str(item["songmid"]).isEmpty ? Self.str(item["mid"]) : Self.str(item["songmid"])
            let name = Self.clean(Self.str(item["songname"]).isEmpty ? Self.str(item["name"]) : Self.str(item["songname"]))
            guard !mid.isEmpty, !name.isEmpty else { continue }
            let singers = (item["singer"] as? [[String: Any]] ?? [])
                .map { Self.str($0["name"]) }
                .filter { !$0.isEmpty }
                .joined(separator: " / ")
            let albumObj = item["album"] as? [String: Any] ?? [:]
            let album = Self.clean(Self.str(item["albumname"]).isEmpty ? Self.str(albumObj["name"]) : Self.str(item["albumname"]))
            let albumMid = Self.str(item["albummid"]).isEmpty ? Self.str(albumObj["mid"]) : Self.str(item["albummid"])
            let intervalSec = Self.intValue(item["interval"])
            let cover = albumMid.isEmpty ? "" : "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(albumMid).jpg"
            songs.append(QQDailySong(
                title: name,
                artists: singers.isEmpty ? "未知艺人" : singers,
                album: album,
                durationMs: intervalSec * 1000,
                coverURL: cover,
                qqMid: mid
            ))
        }
        return songs
    }

    // MARK: - Cookie 工具

    private func cookie(named name: String) -> String? {
        for c in HTTPCookieStorage.shared.cookies ?? [] where c.domain.contains("qq.com") {
            if c.name == name { return c.value }
        }
        return nil
    }

    private func setCookie(name: String, value: String, domain: String = ".qq.com", path: String = "/") {
        let props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path,
            .version: 0
        ]
        if let cookie = HTTPCookie(properties: props) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    private func clearQQCookies() {
        let store = HTTPCookieStorage.shared
        for c in store.cookies ?? [] where c.domain.contains("qq.com") {
            store.deleteCookie(c)
        }
    }

    private func refreshLoginState() {
        isLoggedIn = Self.loginCookieNames.contains { cookie(named: $0) != nil }
        if !isLoggedIn { nickname = "" }
    }

    // MARK: - 网络基础

    private func baseHeaders() -> [String: String] {
        [
            "User-Agent": Self.ua,
            "Referer": "https://y.qq.com/",
            "Accept": "application/json, text/html, */*"
        ]
    }

    private func fetchData(url: URL, headers: [String: String], timeout: TimeInterval = 15) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw QQDailyError.message("网络没有响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw QQDailyError.message("服务器返回 HTTP \(http.statusCode)")
        }
        return data
    }

    private func fetchText(_ url: URL, headers: [String: String], timeout: TimeInterval = 15) async throws -> String {
        let data = try await fetchData(url: url, headers: headers, timeout: timeout)
        guard let text = String(data: data, encoding: .utf8) else {
            throw QQDailyError.message("返回内容编码异常")
        }
        return text
    }

    // MARK: - 持久化

    private static var archiveFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Misheng/QQDaily/archives.json", isDirectory: false)
    }

    private static func loadArchives() -> [QQDailyArchive] {
        guard let data = try? Data(contentsOf: archiveFileURL) else { return [] }
        return (try? JSONDecoder().decode([QQDailyArchive].self, from: data)) ?? []
    }

    private static func saveArchives(_ list: [QQDailyArchive]) {
        do {
            let dir = archiveFileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(list)
            try data.write(to: archiveFileURL, options: .atomic)
        } catch {
            // 本地缓存写入失败不阻塞播放
        }
    }

    // MARK: - 静态工具

    private static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func hash33(_ qrsig: String) -> Int {
        var hash = 0
        for scalar in qrsig.unicodeScalars {
            hash = (hash &* 33 + Int(scalar.value)) & 0x7FFFFFFF
        }
        return hash
    }

    private static func parseTodayRid(html: String) -> String? {
        let itemPattern = "<li\\b[^>]*playlist__item[^>]*>([\\s\\S]*?)</li>"
        guard let itemRegex = try? NSRegularExpression(pattern: itemPattern, options: .caseInsensitive) else { return nil }
        let matches = itemRegex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        for match in matches {
            guard let blockRange = Range(match.range(at: 1), in: html) else { continue }
            let block = String(html[blockRange])
            let name = firstMatch(block, pattern: "playlist__name[^>]*>([^<]*)<") ?? ""
            let rid = firstMatch(block, pattern: "data-rid=\"(\\d+)\"")
            guard let rid = rid, !rid.isEmpty else { continue }
            if name.contains("今日私享") || name.contains("每日推荐") {
                return rid
            }
        }
        return nil
    }

    private static func firstMatch(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func makeURL(_ base: String, _ query: [(String, String)]) -> URL? {
        guard var comps = URLComponents(string: base) else { return nil }
        comps.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        return comps.url
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QQDailyError.message("返回数据格式异常")
        }
        return object
    }

    private static func str(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String {
            if let direct = Int(text) { return direct }
            if let double = Double(text) { return Int(double) }
        }
        return 0
    }

    private static func clean(_ raw: String) -> String {
        var text = raw
        let replacements = [
            "&nbsp;": " ", "&amp;": "&", "&quot;": "\"", "&#39;": "'",
            "&apos;": "'", "&lt;": "<", "&gt;": ">"
        ]
        for (key, value) in replacements {
            text = text.replacingOccurrences(of: key, with: value)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func message(for error: Error) -> String {
        if let daily = error as? QQDailyError {
            return daily.errorDescription ?? "QQ 日推错误"
        }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut: return "请求超时，请检查网络后重试"
            case NSURLErrorNotConnectedToInternet: return "当前没有网络连接"
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost: return "无法连接 QQ 服务器"
            default: break
            }
        }
        return error.localizedDescription
    }
}
