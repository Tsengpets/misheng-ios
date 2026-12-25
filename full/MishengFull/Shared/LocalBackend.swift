import Foundation
enum LocalBackendError: LocalizedError {
case message(String)
var errorDescription: String? {
switch self {
case .message(let text): return text
}
}
}
struct LocalSearchOutcome: Sendable {
let client: String
let label: String
let tracks: [Track]
let error: String?
}
struct LocalResolvedStream: Sendable {
let url: URL
let headers: [String: String]
let ext: String
let qualityLabel: String
let lossless: Bool
let message: String?
}
final class LocalTrackInfo: @unchecked Sendable {
let token: String
let client: String
let sourceShort: String
let sourceLabel: String
let songName: String
let singers: String
let album: String
let durationSeconds: Int
let coverURL: String
var miguContentId = ""
var miguCopyrightId = ""
var miguFormats: [(formatType: String, resourceType: String)] = []
var miguLyricURL = ""
var kuwoRid = ""
var qqMid = ""
var qqAlbumMid = ""
var neteaseId = ""
var lyricText: String?
init(token: String, client: String, sourceShort: String, sourceLabel: String,
songName: String, singers: String, album: String, durationSeconds: Int, coverURL: String) {
self.token = token
self.client = client
self.sourceShort = sourceShort
self.sourceLabel = sourceLabel
self.songName = songName
self.singers = singers
self.album = album
self.durationSeconds = durationSeconds
self.coverURL = coverURL
}
}
final class LocalBackend: @unchecked Sendable {
static let shared = LocalBackend()
static let sources: [SourceInfo] = [
SourceInfo(id: "MiguMusicClient", label: "咪咕音乐", short: "Migu", isDefault: true),
SourceInfo(id: "NeteaseMusicClient", label: "网易云音乐", short: "Netease", isDefault: true),
SourceInfo(id: "KuwoMusicClient", label: "酷我音乐", short: "Kuwo", isDefault: true),
SourceInfo(id: "QQMusicClient", label: "QQ音乐", short: "QQ", isDefault: true)
]
private static let chromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36"
private static let miguKey: [UInt8] = Array("Jk8qzuePiJ1qE3mDYhLQ3T73DtDoAhLP".utf8)
private static let qqCyAPIKey = "1ffdf5733f5d538760e63d7e46ba17438d9f7b9dfc18c51be1109386fd74c3a1"
private let lock = NSLock()
private var infos: [String: LocalTrackInfo] = [:]
private var resolved: [String: LocalResolvedStream] = [:]
private var streamVersion = 0
private var proxyPort: UInt16 = 0
private let proxy = LocalProxyServer()
private let session: URLSession
private init() {
let config = URLSessionConfiguration.ephemeral
config.timeoutIntervalForRequest = 18
config.timeoutIntervalForResource = 60
config.requestCachePolicy = .reloadIgnoringLocalCacheData
config.httpAdditionalHeaders = ["Accept-Language": "zh-CN,zh;q=0.9"]
session = URLSession(configuration: config)
proxy.streamTarget = { [weak self] token in
guard let self else { return nil }
self.lock.lock()
let target = self.resolved[token]
self.lock.unlock()
guard let target else { return nil }
var headers = target.headers
if headers["User-Agent"] == nil { headers["User-Agent"] = Self.chromeUA }
return LocalProxyServer.Target(url: target.url, headers: headers)
}
proxy.coverTarget = { [weak self] token in
guard let self else { return nil }
self.lock.lock()
let info = self.infos[token]
self.lock.unlock()
guard let info, !info.coverURL.isEmpty, let url = URL(string: info.coverURL) else { return nil }
var headers = ["User-Agent": Self.chromeUA, "Accept": "image/avif,image/webp,image/*,*/*;q=0.8"]
if info.client == "NeteaseMusicClient" { headers["Referer"] = "https://music.163.com/" }
if info.client == "QQMusicClient" { headers["Referer"] = "https://y.qq.com/" }
if info.client == "KuwoMusicClient" { headers["Referer"] = "https://www.kuwo.cn/" }
return LocalProxyServer.Target(url: url, headers: headers)
}
}
func start() async throws -> UInt16 {
let port = try await proxy.start()
proxyPort = port
return port
}
func streamURL(for token: String) -> URL? {
guard proxyPort != 0 else { return nil }
lock.lock()
streamVersion += 1
let v = streamVersion
lock.unlock()
return URL(string: "http://127.0.0.1:\(proxyPort)/stream/\(token)?v=\(v)")
}
func coverURL(for token: String) -> URL? {
guard proxyPort != 0 else { return nil }
return URL(string: "http://127.0.0.1:\(proxyPort)/cover/\(token)")
}
func info(for token: String) -> LocalTrackInfo? {
lock.lock()
defer { lock.unlock() }
return infos[token]
}
func registerQQTrack(qqMid: String, title: String, artists: String, album: String, durationMs: Int, coverURL: String) -> Track {
let mid = qqMid.trimmingCharacters(in: .whitespacesAndNewlines)
let info = LocalTrackInfo(token: newToken(), client: "QQMusicClient", sourceShort: "QQ", sourceLabel: "QQ音乐", songName: title, singers: artists.isEmpty ? "未知艺人" : artists, album: album, durationSeconds: max(0, durationMs / 1000), coverURL: coverURL)
info.qqMid = mid
if coverURL.contains("M000") {
let tail = coverURL.components(separatedBy: "M000").last ?? ""
let albumMid = tail.components(separatedBy: ".").first ?? ""
if !albumMid.isEmpty { info.qqAlbumMid = albumMid }
}
return register(info)
}
func resolveDirectOnly(token: String, quality: String) async throws -> LocalResolvedStream {
guard let info = info(for: token) else { throw LocalBackendError.message("未找到这首歌的本地信息") }
let stream = try await resolveDirect(info: info, quality: quality)
storeResolved(token, stream)
return stream
}
private func searchInfo(client: String, keyword: String) async -> [LocalTrackInfo] {
switch client {
case "MiguMusicClient": return (try? await fetchMigu(keyword: keyword)) ?? []
case "KuwoMusicClient": return (try? await fetchKuwo(keyword: keyword)) ?? []
case "QQMusicClient": return (try? await fetchQQ(keyword: keyword)) ?? []
case "NeteaseMusicClient": return (try? await fetchNetease(keyword: keyword)) ?? []
default: return []
}
}
private func storeResolved(_ token: String, _ stream: LocalResolvedStream) {
lock.lock()
resolved[token] = stream
lock.unlock()
}
private func newToken() -> String {
let raw = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
return "local-" + String(raw.prefix(14))
}
private func register(_ info: LocalTrackInfo) -> Track {
lock.lock()
infos[info.token] = info
lock.unlock()
return makeTrack(info)
}
private func makeTrack(_ info: LocalTrackInfo) -> Track {
let extHint: String
let qualityLabel: String
let lossless: Bool
switch info.client {
case "MiguMusicClient":
extHint = "mp3"
qualityLabel = "高品"
lossless = false
case "KuwoMusicClient":
extHint = "flac"
qualityLabel = "无损"
lossless = true
case "QQMusicClient":
extHint = "m4a"
qualityLabel = "高品"
lossless = false
default:
extHint = "mp3"
qualityLabel = "标准"
lossless = false
}
return Track(
token: info.token,
source: info.sourceShort,
sourceLabel: info.sourceLabel,
songName: info.songName,
singers: info.singers,
album: info.album,
ext: extHint,
fileSize: "",
duration: formatDuration(info.durationSeconds),
coverURL: info.coverURL,
hasLyric: true,
lossless: lossless,
quality: "",
qualityLabel: qualityLabel,
qqMid: info.qqMid,
providerId: info.client,
durationMs: info.durationSeconds * 1000
)
}
private static func label(for client: String) -> String {
sources.first(where: { $0.id == client })?.short ?? client
}
private func fetchData(url: URL, headers: [String: String] = [:], method: String = "GET", body: Data? = nil, timeout: TimeInterval = 15) async throws -> Data {
var request = URLRequest(url: url)
request.httpMethod = method
request.timeoutInterval = timeout
for (key, value) in headers {
request.setValue(value, forHTTPHeaderField: key)
}
if let body { request.httpBody = body }
let (data, response) = try await session.data(for: request)
guard let http = response as? HTTPURLResponse else {
throw LocalBackendError.message("网络没有响应")
}
guard (200..<300).contains(http.statusCode) else {
throw LocalBackendError.message("服务器返回 HTTP \(http.statusCode)")
}
return data
}
private func jsonObject(_ data: Data) throws -> [String: Any] {
guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
throw LocalBackendError.message("返回数据格式异常")
}
return object
}
private func str(_ value: Any?) -> String {
if let text = value as? String { return text }
if let number = value as? NSNumber { return number.stringValue }
return ""
}
private func intValue(_ value: Any?) -> Int {
if let number = value as? NSNumber { return number.intValue }
if let text = value as? String {
if let direct = Int(text) { return direct }
if let double = Double(text) { return Int(double) }
}
return 0
}
private func dictList(_ value: Any?) -> [[String: Any]] {
(value as? [[String: Any]]) ?? []
}
private func makeURL(_ base: String, _ query: [(String, String)]) -> URL? {
var comps = URLComponents(string: base)
comps?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
return comps?.url
}
private func formatDuration(_ seconds: Int) -> String {
guard seconds > 0 else { return "" }
return String(format: "%d:%02d", seconds / 60, seconds % 60)
}
private func cleanText(_ raw: String) -> String {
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
private func cleanLRC(_ raw: String) -> String {
var text = raw
let replacements = [
"&apos;": "'", "&quot;": "\"", "&amp;": "&", "&lt;": "<", "&gt;": ">",
"&#39;": "'", "&#10;": "\n"
]
for (key, value) in replacements {
text = text.replacingOccurrences(of: key, with: value)
}
text = text.replacingOccurrences(of: "<br/>", with: "\n")
text = text.replacingOccurrences(of: "<br>", with: "\n")
text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
return text
}
private func miguDecrypt(_ raw: Data) throws -> [String: Any] {
if raw.count > 4, raw[0] == 0xAB, raw[1] == 0xCD, raw[2] == 0x01 {
let seed = Int(raw[3])
var plain = Data()
plain.reserveCapacity(raw.count - 4)
let key = Self.miguKey
for i in 0..<(raw.count - 4) {
var value = Int(raw[4 + i]) + seed - Int(key[i % key.count])
value %= 256
if value < 0 { value += 256 }
plain.append(UInt8(value))
}
return try jsonObject(plain)
}
return try jsonObject(raw)
}
private func miguHeaders() -> [String: String] {
[
"User-Agent": Self.chromeUA,
"Accept": "application/json, text/plain, */*",
"Origin": "https://h5.nf.migu.cn",
"Referer": "https://h5.nf.migu.cn/",
"ua": "Android_migu",
"version": "6.8.8",
"channel": "014021I",
"subchannel": "014021I"
]
}
func search(client: String, keyword: String) async -> LocalSearchOutcome {
let label = Self.label(for: client)
do {
let list: [LocalTrackInfo]
switch client {
case "MiguMusicClient": list = try await fetchMigu(keyword: keyword)
case "KuwoMusicClient": list = try await fetchKuwo(keyword: keyword)
case "QQMusicClient": list = try await fetchQQ(keyword: keyword)
case "NeteaseMusicClient": list = try await fetchNetease(keyword: keyword)
default: list = []
}
let tracks = list.map { register($0) }
return LocalSearchOutcome(client: client, label: label, tracks: tracks, error: nil)
} catch {
return LocalSearchOutcome(client: client, label: label, tracks: [], error: Self.message(for: error))
}
}
private func fetchMigu(keyword: String) async throws -> [LocalTrackInfo] {
let switchJSON = "{\"song\":1,\"album\":0,\"singer\":0,\"tagSong\":1,\"mvSong\":0,\"bestShow\":1}"
guard let url = makeURL("https://c.musicapp.migu.cn/v1.0/content/search_all.do", [
("text", keyword), ("pageNo", "1"), ("pageSize", "20"),
("isCopyright", "1"), ("sort", "1"), ("searchSwitch", switchJSON)
]) else { throw LocalBackendError.message("咪咕搜索地址无效") }
let data = try await fetchData(url: url, headers: miguHeaders(), timeout: 12)
let obj = try miguDecrypt(data)
let songData = obj["songResultData"] as? [String: Any] ?? [:]
let results = dictList(songData["result"])
var infos: [LocalTrackInfo] = []
for item in results.prefix(12) {
let contentId = str(item["contentId"])
let copyrightId = str(item["copyrightId"])
guard !contentId.isEmpty, !copyrightId.isEmpty else { continue }
let name = cleanText(str(item["name"]))
guard !name.isEmpty else { continue }
let singers = dictList(item["singers"]).map { cleanText(str($0["name"])) }.filter { !$0.isEmpty }.joined(separator: " / ")
let album = cleanText(str(dictList(item["albums"]).first?["name"]))
var cover = ""
let images = dictList(item["imgItems"])
if let picked = images.first(where: { str($0["imgSizeType"]) == "02" }) ?? images.first {
cover = str(picked["img"]).replacingOccurrences(of: "http://", with: "https://")
}
let info = LocalTrackInfo(token: newToken(), client: "MiguMusicClient", sourceShort: "咪咕", sourceLabel: "咪咕音乐", songName: name, singers: singers.isEmpty ? "未知艺人" : singers, album: album, durationSeconds: 0, coverURL: cover)
info.miguContentId = contentId
info.miguCopyrightId = copyrightId
info.miguLyricURL = str(item["lyricUrl"])
var seen = Set<String>()
for key in ["rateFormats", "newRateFormats", "audioFormats"] {
for fmt in dictList(item[key]) {
let type = str(fmt["formatType"])
let resource = str(fmt["resourceType"])
guard !type.isEmpty, !resource.isEmpty, !seen.contains(type) else { continue }
if type == "SQ" || type == "Z3D" || type == "ZQ" { continue }
seen.insert(type)
info.miguFormats.append((formatType: type, resourceType: resource))
}
}
infos.append(info)
}
return infos
}
private func fetchKuwo(keyword: String) async throws -> [LocalTrackInfo] {
guard let url = makeURL("http://search.kuwo.cn/r.s", [
("vipver", "1"), ("client", "kt"), ("ft", "music"), ("cluster", "0"),
("strategy", "2012"), ("encoding", "utf8"), ("rformat", "json"), ("mobi", "1"),
("issubtitle", "1"), ("show_copyright_off", "1"), ("pn", "0"), ("rn", "10"), ("all", keyword)
]) else { throw LocalBackendError.message("酷我搜索地址无效") }
let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
let data = try await fetchData(url: url, headers: ["User-Agent": mobileUA], timeout: 12)
let obj = try jsonObject(data)
let items = dictList(obj["abslist"])
var infos: [LocalTrackInfo] = []
for item in items {
let name = cleanText(str(item["SONGNAME"]).isEmpty ? str(item["NAME"]) : str(item["SONGNAME"]))
guard !name.isEmpty else { continue }
let ridRaw = str(item["MUSICRID"]).isEmpty ? str(item["DC_TARGETID"]) : str(item["MUSICRID"])
let rid = ridRaw.replacingOccurrences(of: "MUSIC_", with: "")
guard !rid.isEmpty else { continue }
let artist = cleanText(str(item["ARTIST"]))
let album = cleanText(str(item["ALBUM"]))
let picPath = str(item["web_albumpic_short"])
let cover = picPath.isEmpty ? "" : "https://img4.kuwo.cn/star/albumcover/\(picPath)"
let info = LocalTrackInfo(token: newToken(), client: "KuwoMusicClient", sourceShort: "酷我", sourceLabel: "酷我音乐", songName: name, singers: artist.isEmpty ? "未知艺人" : artist, album: album, durationSeconds: intValue(item["DURATION"]), coverURL: cover)
info.kuwoRid = rid
infos.append(info)
}
return infos
}
private func fetchQQ(keyword: String) async throws -> [LocalTrackInfo] {
guard let url = makeURL("https://c.y.qq.com/soso/fcgi-bin/client_search_cp", [
("p", "1"), ("n", "20"), ("w", keyword), ("format", "json"), ("cr", "1"), ("new_json", "1")
]) else { throw LocalBackendError.message("QQ 搜索地址无效") }
let data = try await fetchData(url: url, headers: [
"User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/"
], timeout: 12)
let obj = try jsonObject(data)
let dataObj = obj["data"] as? [String: Any] ?? [:]
let songObj = dataObj["song"] as? [String: Any] ?? [:]
let list = dictList(songObj["list"])
var infos: [LocalTrackInfo] = []
for item in list.prefix(12) {
let mid = str(item["mid"])
let name = cleanText(str(item["name"]))
guard !mid.isEmpty, !name.isEmpty else { continue }
let singers = dictList(item["singer"]).map { cleanText(str($0["name"])) }.filter { !$0.isEmpty }.joined(separator: " / ")
let albumObj = item["album"] as? [String: Any] ?? [:]
let album = cleanText(str(albumObj["name"]))
let albumMid = str(albumObj["mid"])
let cover = albumMid.isEmpty ? "" : "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(albumMid).jpg"
let info = LocalTrackInfo(token: newToken(), client: "QQMusicClient", sourceShort: "QQ", sourceLabel: "QQ音乐", songName: name, singers: singers.isEmpty ? "未知艺人" : singers, album: album, durationSeconds: intValue(item["interval"]), coverURL: cover)
info.qqMid = mid
info.qqAlbumMid = albumMid
infos.append(info)
}
return infos
}
private func fetchNetease(keyword: String) async throws -> [LocalTrackInfo] {
guard let url = makeURL("https://music.163.com/api/cloudsearch/pc", [
("s", keyword), ("type", "1"), ("offset", "0"), ("limit", "12")
]) else { throw LocalBackendError.message("网易云搜索地址无效") }
let data = try await fetchData(url: url, headers: [
"User-Agent": Self.chromeUA, "Referer": "https://music.163.com/"
], timeout: 12)
let obj = try jsonObject(data)
let result = obj["result"] as? [String: Any] ?? [:]
let songs = dictList(result["songs"])
var infos: [LocalTrackInfo] = []
for item in songs.prefix(10) {
let sid = str(item["id"])
let name = cleanText(str(item["name"]))
guard !sid.isEmpty, !name.isEmpty else { continue }
let singers = dictList(item["ar"]).map { cleanText(str($0["name"])) }.filter { !$0.isEmpty }.joined(separator: " / ")
let al = item["al"] as? [String: Any] ?? [:]
let album = cleanText(str(al["name"]))
let cover = str(al["picUrl"]).replacingOccurrences(of: "http://", with: "https://")
let info = LocalTrackInfo(token: newToken(), client: "NeteaseMusicClient", sourceShort: "网易云", sourceLabel: "网易云音乐", songName: name, singers: singers.isEmpty ? "未知艺人" : singers, album: album, durationSeconds: intValue(item["dt"]) / 1000, coverURL: cover)
info.neteaseId = sid
infos.append(info)
}
return infos
}
func resolve(token: String, quality: String) async throws -> LocalResolvedStream {
guard let info = info(for: token) else {
throw LocalBackendError.message("未找到这首歌的本地信息")
}
do {
let stream = try await resolveDirect(info: info, quality: quality)
storeResolved(token, stream)
return stream
} catch {
if info.client == "NeteaseMusicClient" || info.client == "QQMusicClient" {
if let fb = try? await fallbackResolve(info: info, quality: quality) {
storeResolved(token, fb)
return fb
}
}
throw error
}
}
private func resolveDirect(info: LocalTrackInfo, quality: String) async throws -> LocalResolvedStream {
switch info.client {
case "MiguMusicClient": return try await resolveMigu(info: info, quality: quality)
case "KuwoMusicClient": return try await resolveKuwo(info: info, quality: quality)
case "QQMusicClient": return try await resolveQQ(info: info, quality: quality)
case "NeteaseMusicClient": return try await resolveNetease(info: info, quality: quality)
default: throw LocalBackendError.message("不支持的音源")
}
}
private func resolveMigu(info: LocalTrackInfo, quality: String) async throws -> LocalResolvedStream {
let available = info.miguFormats
guard !available.isEmpty else { throw LocalBackendError.message("咪咕没有可用音质") }
let ordered: [String]
if quality == "standard" {
ordered = ["PQ", "LQ", "HQ"]
} else {
ordered = ["HQ", "PQ", "LQ"]
}
let note: String? = quality == "lossless" ? "咪咕无损需登录，已用高品" : nil
for format in ordered {
guard let fmt = available.first(where: { $0.formatType == format }) else { continue }
if let url = try? await miguListenURL(info: info, formatType: format, resourceType: fmt.resourceType) {
let label = format == "HQ" ? "高品 320K" : (format == "PQ" ? "标准 128K" : "流畅")
return LocalResolvedStream(url: url, headers: ["User-Agent": Self.chromeUA], ext: "mp3", qualityLabel: label, lossless: false, message: note)
}
}
throw LocalBackendError.message("咪咕暂时无法获取播放地址")
}
private func miguListenURL(info: LocalTrackInfo, formatType: String, resourceType: String) async throws -> URL {
guard let url = makeURL("https://c.musicapp.migu.cn/strategy/listen-url/h5/v2.4", [
("contentId", info.miguContentId), ("copyrightId", info.miguCopyrightId),
("resourceType", resourceType), ("netType", "01"), ("toneFlag", formatType),
("scene", ""), ("lowerQualityContentId", info.miguContentId)
]) else { throw LocalBackendError.message("咪咕播放地址无效") }
var headers = miguHeaders()
headers["Content-Type"] = "application/json;charset=UTF-8"
headers["birth"] = "h5page"
headers["signature"] = "1"
let data = try await fetchData(url: url, headers: headers, timeout: 12)
let obj = try miguDecrypt(data)
let dataObj = obj["data"] as? [String: Any] ?? [:]
let urlString = str(dataObj["url"])
guard urlString.hasPrefix("http"), let result = URL(string: urlString) else {
throw LocalBackendError.message("咪咕没有返回播放链接")
}
return result
}
private func resolveKuwo(info: LocalTrackInfo, quality: String) async throws -> LocalResolvedStream {
guard !info.kuwoRid.isEmpty else { throw LocalBackendError.message("酷我歌曲信息缺失") }
let formats: [String]
if quality == "lossless" {
formats = ["flac", "mp3"]
} else if quality == "standard" {
formats = ["mp3"]
} else {
formats = ["mp3", "flac"]
}
for format in formats {
if let url = try? await kuwoURL(rid: info.kuwoRid, format: format) {
let label = format == "flac" ? "无损 FLAC" : "高品 MP3"
return LocalResolvedStream(url: url, headers: ["User-Agent": "okhttp/3.10.0"], ext: format, qualityLabel: label, lossless: format == "flac", message: nil)
}
}
throw LocalBackendError.message("酷我暂时无法获取播放地址")
}
private func kuwoURL(rid: String, format: String) async throws -> URL {
let query = "user=0&corp=kuwo&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk&p2p=1&type=convert_url2&sig=0&format=\(format)&rid=\(rid)"
let encrypted = KuwoDES.encryptQuery(query)
guard let url = makeURL("http://mobi.kuwo.cn/mobi.s", [("f", "kuwo"), ("q", encrypted)]) else {
throw LocalBackendError.message("酷我播放地址无效")
}
let data = try await fetchData(url: url, headers: ["User-Agent": "okhttp/3.10.0"], timeout: 12)
let text = String(data: data, encoding: .utf8) ?? ""
let pattern = "http[^\\s$\"]+"
guard let regex = try? NSRegularExpression(pattern: pattern) else {
throw LocalBackendError.message("酷我解析失败")
}
let ns = text as NSString
guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
throw LocalBackendError.message("酷我没有返回播放链接")
}
let found = ns.substring(with: match.range).replacingOccurrences(of: "&amp;", with: "&")
guard let result = URL(string: found) else {
throw LocalBackendError.message("酷我播放链接无效")
}
return result
}
private func resolveQQ(info: LocalTrackInfo, quality: String) async throws -> LocalResolvedStream {
guard !info.qqMid.isEmpty else { throw LocalBackendError.message("QQ 歌曲信息缺失") }
let ruleTemplates = SourceRuleStore.shared.qqResolverTemplates()
if !ruleTemplates.isEmpty {
for template in ruleTemplates {
if let stream = try? await qqRuleResolve(template: template, info: info) {
return stream
}
}
}
if let stream = try? await qqXunhuisi(mid: info.qqMid, info: info) {
return stream
}
if let stream = try? await qqCyAPI(mid: info.qqMid, info: info) {
return stream
}
if let stream = try? await qqHK0(mid: info.qqMid, info: info) {
return stream
}
throw LocalBackendError.message("QQ 音乐暂时无法获取播放地址")
}
private func qqMetadataMatches(info: LocalTrackInfo, title: String, singers: String, durationSeconds: Int = 0) -> Bool {
if title.isEmpty && singers.isEmpty { return true }
let target = TrackIdentity(title: info.songName, artists: TrackMatcher.splitArtists(info.singers), album: info.album, durationMs: info.durationSeconds * 1000, qqMid: info.qqMid, localId: "qq", coverURL: info.coverURL)
let checkTitle = title.isEmpty ? info.songName : title
let checkSingers = singers.isEmpty ? info.singers : singers
let checkDuration = durationSeconds > 0 ? durationSeconds : info.durationSeconds
return TrackMatcher.score(title: checkTitle, artists: checkSingers, album: info.album, durationSeconds: checkDuration, target: target) != nil
}
private func qqRuleResolve(template: String, info: LocalTrackInfo) async throws -> LocalResolvedStream {
let filled = template.replacingOccurrences(of: "{mid}", with: info.qqMid)
guard let url = URL(string: filled) else { throw LocalBackendError.message("QQ 规则模板地址无效") }
let data = try await fetchData(url: url, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/"], timeout: 12)
let obj = try jsonObject(data)
let candidates = [str(obj["music_url"]), str(obj["url"]), str(obj["song_play_url_hq"]), str(obj["song_play_url_sq"]), str(obj["song_play_url"])]
guard let musicURL = candidates.first(where: { $0.hasPrefix("http") }), let result = URL(string: musicURL) else {
throw LocalBackendError.message("QQ 规则接口没有返回链接")
}
let respTitle = cleanText(str(obj["title"]).isEmpty ? str(obj["song_title"]).isEmpty ? str(obj["name"]).isEmpty ? str(obj["song_name"]) : str(obj["name"]) : str(obj["song_title"]) : str(obj["title"]))
let respSinger = cleanText(str(obj["singer"]).isEmpty ? str(obj["singer_name"]) : str(obj["singer"]))
guard qqMetadataMatches(info: info, title: respTitle, singers: respSinger, durationSeconds: 0) else {
throw LocalBackendError.message("QQ 规则接口返回的歌曲与目标不一致")
}
if let lyric = obj["lyric"] as? String, !lyric.isEmpty {
info.lyricText = cleanLRC(lyric)
}
let ext = extFromURL(musicURL)
let label = ext == "flac" ? "无损 FLAC" : (ext == "m4a" ? "高品 AAC" : "高品 MP3")
return LocalResolvedStream(url: result, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/"], ext: ext, qualityLabel: label, lossless: ext == "flac", message: nil)
}
private func extFromURL(_ urlString: String) -> String {
let lower = urlString.lowercased()
let path = lower.components(separatedBy: "?").first ?? lower
if path.contains(".flac") { return "flac" }
if path.contains(".m4a") { return "m4a" }
if path.contains(".ogg") { return "ogg" }
if path.contains(".wav") { return "wav" }
return "mp3"
}
private func qqXunhuisi(mid: String, info: LocalTrackInfo) async throws -> LocalResolvedStream {
guard let url = makeURL("https://api.xunhuisi.store/API/QQMusic/Song.php", [("mid", mid), ("type", "json")]) else {
throw LocalBackendError.message("QQ 解析地址无效")
}
let data = try await fetchData(url: url, headers: ["User-Agent": Self.chromeUA], timeout: 12)
let obj = try jsonObject(data)
let musicURL = str(obj["music_url"])
guard musicURL.hasPrefix("http"), let result = URL(string: musicURL) else {
throw LocalBackendError.message("QQ 巡回接口没有返回链接")
}
let respTitle = cleanText(str(obj["title"]))
let respSinger = cleanText(str(obj["singer"]))
guard qqMetadataMatches(info: info, title: respTitle, singers: respSinger, durationSeconds: 0) else {
throw LocalBackendError.message("QQ 解析返回的歌曲与目标不一致")
}
if let lyric = obj["lyric"] as? String, !lyric.isEmpty {
info.lyricText = cleanLRC(lyric)
}
let ext = extFromURL(musicURL)
let label = ext == "flac" ? "无损 FLAC" : (ext == "m4a" ? "高品 AAC" : "高品 MP3")
return LocalResolvedStream(url: result, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/"], ext: ext, qualityLabel: label, lossless: ext == "flac", message: nil)
}
private func qqCyAPI(mid: String, info: LocalTrackInfo) async throws -> LocalResolvedStream {
guard let url = makeURL("https://cyapi.top/API/qq_music.php", [
("apikey", Self.qqCyAPIKey), ("type", "json"), ("mid", mid), ("quality", "lossless")
]) else { throw LocalBackendError.message("QQ 解析地址无效") }
let data = try await fetchData(url: url, headers: ["User-Agent": Self.chromeUA], timeout: 12)
let obj = try jsonObject(data)
let musicURL = str(obj["url"])
guard musicURL.hasPrefix("http"), let result = URL(string: musicURL) else {
throw LocalBackendError.message("QQ cy 接口没有返回链接")
}
let respName = cleanText(str(obj["name"]))
let respArtists = dictList(obj["artists"]).map { cleanText(str($0["name"])) }.filter { !$0.isEmpty }.joined(separator: " / ")
let respDuration = intValue(obj["duration"])
guard qqMetadataMatches(info: info, title: respName, singers: respArtists, durationSeconds: respDuration) else {
throw LocalBackendError.message("QQ cy 接口返回的歌曲与目标不一致")
}
if let lyricObj = obj["lyric"] as? [String: Any], let lyric = lyricObj["text"] as? String, !lyric.isEmpty {
info.lyricText = cleanLRC(lyric)
}
let ext = extFromURL(musicURL)
let label = ext == "flac" ? "无损 FLAC" : (ext == "m4a" ? "高品 AAC" : "高品 MP3")
return LocalResolvedStream(url: result, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/"], ext: ext, qualityLabel: label, lossless: ext == "flac", message: nil)
}
private func qqHK0(mid: String, info: LocalTrackInfo) async throws -> LocalResolvedStream {
guard let url = makeURL("https://api.hk0.cc/api/qqmusic", [("mid", mid)]) else {
throw LocalBackendError.message("QQ 解析地址无效")
}
let data = try await fetchData(url: url, headers: ["User-Agent": Self.chromeUA], timeout: 12)
let obj = try jsonObject(data)
let candidates = [str(obj["song_play_url_sq"]), str(obj["song_play_url_hq"]), str(obj["song_play_url"])]
guard let musicURL = candidates.first(where: { $0.hasPrefix("http") }), let result = URL(string: musicURL) else {
throw LocalBackendError.message("QQ hk0 接口没有返回链接")
}
let respTitle = cleanText(str(obj["song_title"]).isEmpty ? str(obj["song_name"]) : str(obj["song_title"]))
let respSinger = cleanText(str(obj["singer_name"]))
let respDuration = intValue(obj["song_play_time"])
guard qqMetadataMatches(info: info, title: respTitle, singers: respSinger, durationSeconds: respDuration) else {
throw LocalBackendError.message("QQ hk0 接口返回的歌曲与目标不一致")
}
let ext = extFromURL(musicURL)
let label = ext == "flac" ? "无损 FLAC" : (ext == "m4a" ? "高品 AAC" : "高品 MP3")
return LocalResolvedStream(url: result, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/"], ext: ext, qualityLabel: label, lossless: ext == "flac", message: nil)
}
private func resolveNetease(info: LocalTrackInfo, quality: String) async throws -> LocalResolvedStream {
guard !info.neteaseId.isEmpty, let url = URL(string: "https://music.163.com/song/media/outer/url?id=\(info.neteaseId).mp3") else {
throw LocalBackendError.message("网易云歌曲信息缺失")
}
var request = URLRequest(url: url)
request.timeoutInterval = 12
request.setValue(Self.chromeUA, forHTTPHeaderField: "User-Agent")
request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
request.setValue("bytes=0-511", forHTTPHeaderField: "Range")
let (_, response) = try await session.bytes(for: request)
guard let http = response as? HTTPURLResponse, let finalURL = response.url else {
throw LocalBackendError.message("网易云没有响应")
}
let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
let finalText = finalURL.absoluteString.lowercased()
guard (http.statusCode == 200 || http.statusCode == 206),
!finalText.contains("/404"),
mime.contains("audio") || mime.contains("octet-stream") || mime.contains("mpeg") else {
throw LocalBackendError.message("网易云该曲没有可用外链")
}
return LocalResolvedStream(url: finalURL, headers: ["User-Agent": Self.chromeUA, "Referer": "https://music.163.com/"], ext: "mp3", qualityLabel: "标准", lossless: false, message: nil)
}
private func fallbackResolve(info: LocalTrackInfo, quality: String) async throws -> LocalResolvedStream {
let keyword = "\(info.songName) \(info.singers)".trimmingCharacters(in: .whitespacesAndNewlines)
let target = TrackIdentity(title: info.songName, artists: TrackMatcher.splitArtists(info.singers), album: info.album, durationMs: info.durationSeconds * 1000, qqMid: info.qqMid, localId: TrackMatcher.normalize(info.client), coverURL: info.coverURL)
let priority = SourceHealthCenter.shared.priorityOrder()
var candidates: [LocalTrackInfo] = []
for client in priority {
if client == info.client { continue }
let list = await searchInfo(client: client, keyword: keyword)
candidates.append(contentsOf: list)
}
guard let candidate = TrackMatcher.pickBest(candidates, target: target, sourcePriority: priority, title: { $0.songName }, artists: { $0.singers }, album: { $0.album }, durationSeconds: { $0.durationSeconds }, providerId: { $0.client }, qqMid: { $0.qqMid }) else {
throw LocalBackendError.message("未找到《\(info.songName)》- \(info.singers) 的同名同歌手音源，已停止播放以免错配")
}
let stream = try await resolveDirect(info: candidate, quality: quality)
let message = "已严格匹配 \(candidate.sourceLabel)：\(candidate.songName) - \(candidate.singers)"
return LocalResolvedStream(url: stream.url, headers: stream.headers, ext: stream.ext, qualityLabel: stream.qualityLabel, lossless: stream.lossless, message: stream.message ?? message)
}
private static func normalized(_ text: String) -> String {
String(text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation })
}
func lyric(token: String) async -> String {
guard let info = info(for: token) else { return "" }
if let cached = info.lyricText, !cached.isEmpty { return cached }
var text = ""
switch info.client {
case "MiguMusicClient":
if !info.miguLyricURL.isEmpty, let url = URL(string: info.miguLyricURL),
let data = try? await fetchData(url: url, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.migu.cn/"], timeout: 12) {
text = String(data: data, encoding: .utf8) ?? ""
}
case "KuwoMusicClient":
if !info.kuwoRid.isEmpty,
let url = makeURL("https://m.kuwo.cn/newh5/singles/songinfoandlrc", [("musicId", info.kuwoRid)]),
let data = try? await fetchData(url: url, headers: ["User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148", "Referer": "https://m.kuwo.cn/"], timeout: 12),
let obj = try? jsonObject(data) {
let dataObj = obj["data"] as? [String: Any] ?? [:]
let rows = dictList(dataObj["lrclist"])
var lines: [(Double, String)] = []
for row in rows {
let lyric = cleanText(str(row["lineLyric"]))
let seconds = Double(str(row["time"])) ?? 0
if !lyric.isEmpty { lines.append((seconds, lyric)) }
}
lines.sort { $0.0 < $1.0 }
text = lines.map { line in
let ms = Int((line.0 * 1000).rounded())
return String(format: "[%02d:%02d.%02d]%@", ms / 60000, (ms / 1000) % 60, (ms % 1000) / 10, line.1)
}.joined(separator: "\n")
}
case "QQMusicClient":
if !info.qqMid.isEmpty,
let url = makeURL("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg", [
("songmid", info.qqMid), ("g_tk", "5381"), ("loginUin", "0"), ("hostUin", "0"),
("format", "json"), ("inCharset", "utf8"), ("outCharset", "utf-8"), ("platform", "yqq")
]),
let data = try? await fetchData(url: url, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/portal/player.html"], timeout: 12),
let obj = try? jsonObject(data),
let encoded = obj["lyric"] as? String, let decoded = Data(base64Encoded: encoded),
let raw = String(data: decoded, encoding: .utf8) {
text = cleanLRC(raw)
}
case "NeteaseMusicClient":
if !info.neteaseId.isEmpty,
let url = makeURL("https://music.163.com/api/song/lyric", [("id", info.neteaseId), ("lv", "1"), ("kv", "1"), ("tv", "-1")]),
let data = try? await fetchData(url: url, headers: ["User-Agent": Self.chromeUA, "Referer": "https://music.163.com/"], timeout: 12),
let obj = try? jsonObject(data) {
let lrc = obj["lrc"] as? [String: Any] ?? [:]
text = str(lrc["lyric"])
}
default:
break
}
if !text.isEmpty {
info.lyricText = text
}
return text
}
func parsePlaylist(url raw: String) async throws -> PlaylistParseResult {
let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
guard !link.isEmpty, let comps = URLComponents(string: link) else {
throw LocalBackendError.message("歌单链接格式不正确")
}
let host = (comps.host ?? "").lowercased()
if host.contains("music.163.com") || host.contains("163cn.tv") || link.contains("music.163.com") {
return try await parseNeteasePlaylist(link: link)
}
if host.contains("y.qq.com") || host.contains("i.y.qq.com") || host.contains("c.y.qq.com") {
return try await parseQQPlaylist(link: link)
}
throw LocalBackendError.message("独立模式支持网易云音乐、QQ音乐歌单链接；其他音源请切到电脑后端模式")
}
private func parseNeteasePlaylist(link: String) async throws -> PlaylistParseResult {
let id = Self.firstMatch(in: link, pattern: "(?:[?&]id=|/playlist/)(\\d+)") ?? ""
guard !id.isEmpty else { throw LocalBackendError.message("没有在链接里找到网易云歌单 ID") }
guard let url = makeURL("https://music.163.com/api/v6/playlist/detail", [("id", id), ("n", "1000")]) else {
throw LocalBackendError.message("网易云歌单地址无效")
}
let data = try await fetchData(url: url, headers: ["User-Agent": Self.chromeUA, "Referer": "https://music.163.com/"], timeout: 25)
let obj = try jsonObject(data)
let playlist = obj["playlist"] as? [String: Any] ?? [:]
let name = str(playlist["name"])
let cover = str(playlist["coverImgUrl"]).replacingOccurrences(of: "http://", with: "https://")
let tracks = dictList(playlist["tracks"]).compactMap { item -> PlaylistTrack? in
let title = cleanText(str(item["name"]))
guard !title.isEmpty else { return nil }
let artists = dictList(item["ar"]).map { cleanText(str($0["name"])) }.filter { !$0.isEmpty }
let al = item["al"] as? [String: Any] ?? [:]
let album = cleanText(str(al["name"]))
let coverURL = str(al["picUrl"]).replacingOccurrences(of: "http://", with: "https://")
return PlaylistTrack(title: title, artists: artists, album: album, durationMs: intValue(item["dt"]), coverURL: coverURL)
}
guard !tracks.isEmpty else { throw LocalBackendError.message("网易云歌单里没有可读取的曲目") }
return PlaylistParseResult(source: "网易云音乐", name: name, coverURL: cover, description: "", trackCount: tracks.count, tracks: tracks)
}
private func parseQQPlaylist(link: String) async throws -> PlaylistParseResult {
let id = Self.firstMatch(in: link, pattern: "(?:disstid=|/playlist/)(\\d+)") ?? ""
guard !id.isEmpty else { throw LocalBackendError.message("没有在链接里找到 QQ 音乐歌单 ID") }
guard let url = makeURL("https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg", [
("disstid", id), ("type", "1"), ("json", "1"), ("utf8", "1"), ("onlysong", "0"),
("format", "json"), ("inCharset", "utf8"), ("outCharset", "utf-8"), ("notice", "0"),
("platform", "yqq.json"), ("hostuin", "0")
]) else { throw LocalBackendError.message("QQ 歌单地址无效") }
let data = try await fetchData(url: url, headers: ["User-Agent": Self.chromeUA, "Referer": "https://y.qq.com/n/ryqq/playlist/\(id)"], timeout: 25)
var text = String(data: data, encoding: .utf8) ?? ""
if let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}") {
text = String(text[first...last])
}
guard let obj = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
throw LocalBackendError.message("QQ 歌单返回格式异常")
}
let cdlist = dictList(obj["cdlist"])
guard let cd = cdlist.first else { throw LocalBackendError.message("QQ 歌单不存在或未公开") }
let name = str(cd["dissname"])
let cover = str(cd["logo"]).replacingOccurrences(of: "http://", with: "https://")
let tracks = dictList(cd["songlist"]).compactMap { item -> PlaylistTrack? in
let title = cleanText(str(item["songname"]).isEmpty ? str(item["name"]) : str(item["songname"]))
guard !title.isEmpty else { return nil }
let artists = dictList(item["singer"]).map { cleanText(str($0["name"])) }.filter { !$0.isEmpty }
let albumObj = item["album"] as? [String: Any] ?? [:]
let album = cleanText(str(item["albumname"]).isEmpty ? str(albumObj["name"]) : str(item["albumname"]))
let albumMid = str(item["albummid"]).isEmpty ? str(albumObj["mid"]) : str(item["albummid"])
let coverURL = albumMid.isEmpty ? cover : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albumMid).jpg"
let songMid = str(item["songmid"]).isEmpty ? str(item["mid"]) : str(item["songmid"])
return PlaylistTrack(title: title, artists: artists, album: album, durationMs: intValue(item["interval"]) * 1000, coverURL: coverURL, qqMid: songMid)
}
guard !tracks.isEmpty else { throw LocalBackendError.message("QQ 歌单里没有可读取的曲目") }
return PlaylistParseResult(source: "QQ音乐", name: name, coverURL: cover, description: "", trackCount: tracks.count, tracks: tracks)
}
private static func firstMatch(in text: String, pattern: String) -> String? {
guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
let ns = text as NSString
guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
if match.numberOfRanges >= 2 {
return ns.substring(with: match.range(at: 1))
}
return nil
}
static func message(for error: Error) -> String {
if let local = error as? LocalBackendError {
return local.errorDescription ?? "本地音源错误"
}
let ns = error as NSError
if ns.domain == NSURLErrorDomain {
switch ns.code {
case NSURLErrorTimedOut: return "请求超时，请检查网络后重试"
case NSURLErrorNotConnectedToInternet: return "当前没有网络连接"
case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost: return "无法连接音源服务器"
default: break
}
}
return error.localizedDescription
}
}
