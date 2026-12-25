import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit
enum ConnectionState: Equatable {
case unknown
case checking
case online(String)
case offline(String)
}
enum RunMode: String {
case standalone
case remote
}
@MainActor
final class PlayerStore: ObservableObject {
static let serverKey = "misheng.server.url"
static let modeKey = "misheng.run.mode"
static let qualityKey = "misheng.quality"
static let selectedSourcesKey = "misheng.sources.selected.v1"
static let defaultServer = "http://192.168.1.8:5000"
@Published var runMode: RunMode = .standalone {
didSet {
guard initialized, oldValue != runMode else { return }
UserDefaults.standard.set(runMode.rawValue, forKey: Self.modeKey)
resetForServerChange()
refreshConnection()
}
}
@Published var preferredQuality: String = "high" {
didSet { UserDefaults.standard.set(preferredQuality, forKey: Self.qualityKey) }
}
@Published var baseURLString: String {
didSet {
UserDefaults.standard.set(baseURLString, forKey: Self.serverKey)
guard initialized, oldValue != baseURLString else { return }
resetForServerChange()
refreshConnection()
}
}
@Published var connection: ConnectionState = .unknown
@Published var backendVersion: String = ""
@Published var sources: [SourceInfo] = []
@Published var selectedSourceIDs: Set<String> = []
@Published var shuffleEnabled: Bool = false
@Published var repeatMode: Int = 0
@Published var volume: Float = {
    let saved = UserDefaults.standard.double(forKey: "misheng.volume")
    guard saved > 0 else { return 1.0 }
    return Float(max(0, min(1, saved)))
}() {
    didSet {
        player?.volume = volume
        UserDefaults.standard.set(Double(volume), forKey: "misheng.volume")
    }
}
var isStandalone: Bool { runMode == .standalone }
@Published var query: String = ""
@Published var isSearching: Bool = false
@Published var tracks: [Track] = []
@Published var searchGroups: [SearchGroup] = []
@Published var activeSourceIDs: Set<String> = []
@Published var searchStatus: String = ""
@Published var searchError: String?
@Published var hasSearched: Bool = false
@Published var isImportingPlaylist: Bool = false
@Published var playlistImportError: String?
@Published var resolvingTrackToken: String?
@Published var currentTrack: Track?
@Published var currentToken: String?
@Published var currentQualityLabel: String = ""
@Published var isPlaying: Bool = false
@Published var isBuffering: Bool = false
@Published var currentTime: Double = 0
@Published var duration: Double = 0
@Published var playbackError: String?
@Published var showNowPlaying: Bool = false
@Published var lyrics: [LyricLine] = []
@Published var lyricsLoading: Bool = false
@Published var currentLyricIndex: Int = -1
@Published var toast: String?
private let api = APIClient()
private var player: AVPlayer?
/// 舞台层挂载音频处理 tap 的回调；默认 nil，旧逻辑不受影响。
/// 闭包在每个 AVPlayerItem 创建后、替换当前 item 之前被调用，由舞台层负责持有 tap 对象直到 item 释放。
var installAudioTap: ((AVPlayerItem, @escaping () -> Void) -> Void)?
private var timeObserver: Any?
private var statusCancellable: AnyCancellable?
private var timeControlCancellable: AnyCancellable?
private var endObserver: NSObjectProtocol?
private var interruptionObserver: NSObjectProtocol?
private var searchTask: Task<Void, Never>?
private var resolveTask: Task<Void, Never>?
private var toastTask: Task<Void, Never>?
private var connectionTask: Task<Void, Never>?
private var lyricTask: Task<Void, Never>?
private var artworkTask: Task<Void, Never>?
private var nowPlayingArtwork: UIImage?
var artworkImage: UIImage? { nowPlayingArtwork }
private var lastNowPlayingPush = Date.distantPast
private var lastBootID: String = ""
private var wantsToPlay: Bool = false
private var recoveryTask: Task<Void, Never>?
private var recoveryInFlight: Bool = false
private var recoveryAttempts: Int = 0
private var recoveryGeneration: Int = 0
private var localStreamTask: Task<Void, Never>?
private var isOfflineFilePlayback: Bool = false
private var initialized: Bool = false
var baseURL: URL? { Self.normalize(baseURLString) }
static func normalize(_ raw: String) -> URL? {
var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
if s.isEmpty { return nil }
if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
s = "http://" + s
}
while s.hasSuffix("/") { s.removeLast() }
guard let url = URL(string: s), let host = url.host, !host.isEmpty else { return nil }
return url
}
init() {
let saved = UserDefaults.standard.string(forKey: Self.serverKey) ?? Self.defaultServer
baseURLString = saved
let savedMode = UserDefaults.standard.string(forKey: Self.modeKey) ?? RunMode.standalone.rawValue
runMode = RunMode(rawValue: savedMode) ?? .standalone
let savedQuality = UserDefaults.standard.string(forKey: Self.qualityKey) ?? "high"
preferredQuality = savedQuality.isEmpty ? "high" : savedQuality
configureAudioSession()
setupRemoteCommands()
setupInterruptionObserver()
initialized = true
refreshConnection()
}
func refreshConnection() {
connectionTask?.cancel()
if isStandalone {
connection = .checking
connectionTask = Task { [weak self] in
guard let self else { return }
do {
_ = try await LocalBackend.shared.start()
if Task.isCancelled { return }
self.lastBootID = "standalone"
self.backendVersion = "1.2.0-standalone"
self.connection = .online("standalone")
await self.loadSources()
} catch {
if Task.isCancelled { return }
self.connection = .offline("内置音源启动失败：\(LocalBackend.message(for: error))")
}
}
return
}
guard let base = baseURL else {
connection = .offline("地址格式不正确")
return
}
connection = .checking
connectionTask = Task { [weak self] in
guard let self else { return }
do {
let status = try await self.api.status(base: base)
if Task.isCancelled { return }
var bootChanged = false
if let bid = status.bootId, !bid.isEmpty {
if !self.lastBootID.isEmpty && self.lastBootID != bid && self.currentTrack != nil {
bootChanged = true
}
self.lastBootID = bid
}
self.backendVersion = status.serverVersion ?? ""
self.connection = .online(status.bootId ?? "")
await self.loadSources()
if bootChanged && !Task.isCancelled {
self.recoverCurrentTrack(reason: "电脑后端已重启，正在自动重新搜索续播…")
}
} catch {
if Task.isCancelled { return }
self.connection = .offline(Self.describe(error))
}
}
}
private func loadSources() async {
if isStandalone {
let list = LocalBackend.sources
sources = list
applyLoadedSources(list)
return
}
guard let base = baseURL else { return }
do {
let list = try await api.sources(base: base)
if Task.isCancelled { return }
sources = list
applyLoadedSources(list)
} catch {
}
}
private func applyLoadedSources(_ list: [SourceInfo]) {
let valid = Set(list.map { $0.id })
var chosen = selectedSourceIDs.intersection(valid)
if chosen.isEmpty {
let saved = Set(UserDefaults.standard.stringArray(forKey: Self.selectedSourcesKey) ?? [])
chosen = saved.intersection(valid)
}
if chosen.isEmpty {
let defaults = list.filter { $0.isDefault }.map { $0.id }
chosen = Set(defaults.isEmpty ? list.map { $0.id } : defaults)
}
selectedSourceIDs = chosen
persistSelectedSources()
}
private func persistSelectedSources() {
UserDefaults.standard.set(Array(selectedSourceIDs), forKey: Self.selectedSourcesKey)
}
func applyServer(_ raw: String) {
let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
baseURLString = trimmed.isEmpty ? Self.defaultServer : trimmed
}
private func resetForServerChange() {
searchTask?.cancel()
searchTask = nil
resolveTask?.cancel()
resolveTask = nil
resolvingTrackToken = nil
isImportingPlaylist = false
playlistImportError = nil
recoveryTask?.cancel()
recoveryTask = nil
localStreamTask?.cancel()
localStreamTask = nil
recoveryInFlight = false
recoveryAttempts = 0
recoveryGeneration += 1
wantsToPlay = false
lastBootID = ""
backendVersion = ""
isSearching = false
activeSourceIDs = []
tracks = []
searchGroups = []
hasSearched = false
searchStatus = ""
searchError = nil
sources = []
selectedSourceIDs = []
player?.pause()
player?.replaceCurrentItem(with: nil)
currentTrack = nil
currentToken = nil
currentQualityLabel = ""
isPlaying = false
isBuffering = false
currentTime = 0
duration = 0
lyrics = []
currentLyricIndex = -1
playbackError = nil
nowPlayingArtwork = nil
MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
}
func toggleSource(_ id: String) {
if selectedSourceIDs.contains(id) {
if selectedSourceIDs.count > 1 {
selectedSourceIDs.remove(id)
} else {
toastMessage("至少保留一个音源")
}
} else {
selectedSourceIDs.insert(id)
}
persistSelectedSources()
}
func isSourceEnabled(_ id: String) -> Bool {
selectedSourceIDs.contains(id)
}
func setSourceEnabled(_ id: String, _ enabled: Bool) {
if enabled {
selectedSourceIDs.insert(id)
} else if selectedSourceIDs.contains(id) {
if selectedSourceIDs.count > 1 {
selectedSourceIDs.remove(id)
} else {
toastMessage("至少保留一个音源")
}
}
persistSelectedSources()
}
private func orderedSelectedSourceIDs() -> [String] {
var selected = sources.map { $0.id }.filter { selectedSourceIDs.contains($0) }
if selected.isEmpty {
let defaults = sources.filter { $0.isDefault }.map { $0.id }
selected = defaults.isEmpty ? Array(selectedSourceIDs) : defaults
}
if selected.isEmpty { selected = ["MiguMusicClient"] }
let order = SourceHealthCenter.shared.priorityOrder()
return selected.sorted { TrackMatcher.priorityIndex(of: $0, in: order) < TrackMatcher.priorityIndex(of: $1, in: order) }
}
func openLocalFiles() {
searchTask?.cancel()
searchTask = nil
resolveTask?.cancel()
resolveTask = nil
resolvingTrackToken = nil
isSearching = false
activeSourceIDs = []
searchError = nil
searchGroups = []
let list = LocalFileLibrary.shared.allTracks
tracks = list
hasSearched = true
searchStatus = list.isEmpty ? "还没有本地文件，可从文件 App 导入音频" : "本地文件 · 共 \(list.count) 首"
}
var displayGroups: [SearchGroup] {
let groups = searchGroups
guard !groups.isEmpty else { return [] }
let tokens = Set(tracks.map { $0.token })
let total = groups.reduce(0) { $0 + $1.variants.count }
guard total == tracks.count, groups.allSatisfy({ tokens.contains($0.primary.token) }) else { return [] }
return groups
}
func startSearch() {
let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
guard !keyword.isEmpty else { return }
if !isStandalone, baseURL == nil {
toastMessage("请先在设置中填写正确的服务器地址")
return
}
searchTask?.cancel()
searchTask = nil
tracks = []
searchGroups = []
hasSearched = true
searchError = nil
activeSourceIDs = []
isSearching = true
searchStatus = "搜索中…"
var srcs = orderedSelectedSourceIDs()
if srcs.isEmpty { srcs = ["MiguMusicClient"] }
if isStandalone {
let localSources = srcs
searchTask = Task { [weak self] in
guard let self else { return }
await self.runLocalSearch(keyword: keyword, sourceIDs: localSources)
}
return
}
guard let base = baseURL else { return }
let stream = api.search(base: base, keyword: keyword, sources: srcs)
searchTask = Task { [weak self] in
guard let self else { return }
do {
for try await event in stream {
if Task.isCancelled { break }
self.handle(event)
}
} catch {
if !Task.isCancelled {
self.searchError = Self.describe(error)
}
}
if !Task.isCancelled {
self.isSearching = false
self.activeSourceIDs = []
self.rebuildSearchGroups()
if self.tracks.isEmpty {
self.searchStatus = ""
} else {
self.searchStatus = self.searchGroups.count < self.tracks.count ? "共 \(self.tracks.count) 首 · \(self.searchGroups.count) 行（同名同歌手已合并）" : "共 \(self.tracks.count) 首"
}
}
}
}
private func rebuildSearchGroups() {
searchGroups = SearchGrouper.group(tracks, sourcePriority: SourceHealthCenter.shared.priorityOrder())
}
private func runLocalSearch(keyword: String, sourceIDs: [String]) async {
activeSourceIDs = Set(sourceIDs)
var firstError: String?
await withTaskGroup(of: (LocalSearchOutcome, Int).self) { group in
for src in sourceIDs {
group.addTask {
let started = Date()
let outcome = await LocalBackend.shared.search(client: src, keyword: keyword)
let ms = Int(Date().timeIntervalSince(started) * 1000)
return (outcome, ms)
}
}
for await (outcome, ms) in group {
if Task.isCancelled {
group.cancelAll()
break
}
activeSourceIDs.remove(outcome.client)
SourceHealthCenter.shared.recordSearch(source: outcome.client, latencyMs: ms, error: outcome.error)
if let error = outcome.error, outcome.tracks.isEmpty {
if firstError == nil { firstError = "\(outcome.label)：\(error)" }
}
for track in outcome.tracks {
tracks.append(track)
searchStatus = "已找到 \(tracks.count) 首…"
}
}
}
if Task.isCancelled { return }
isSearching = false
activeSourceIDs = []
rebuildSearchGroups()
if tracks.isEmpty {
searchError = firstError
searchStatus = ""
} else {
searchError = nil
searchStatus = searchGroups.count < tracks.count ? "共 \(tracks.count) 首 · \(searchGroups.count) 行（同名同歌手已合并）" : "共 \(tracks.count) 首"
}
}
func cancelSearch() {
searchTask?.cancel()
searchTask = nil
isSearching = false
activeSourceIDs = []
searchGroups = []
searchStatus = tracks.isEmpty ? "" : "共 \(tracks.count) 首"
}
private func currentSourceIDs() -> [String] {
var srcs = sources.map { $0.id }.filter { selectedSourceIDs.contains($0) }
if srcs.isEmpty {
let defaults = sources.filter { $0.isDefault }.map { $0.id }
srcs = defaults.isEmpty ? Array(selectedSourceIDs) : defaults
}
if srcs.isEmpty { srcs = ["MiguMusicClient"] }
return srcs
}
@MainActor
func importPlaylist(url raw: String) async -> Bool {
let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
if !isStandalone, baseURL == nil {
playlistImportError = "服务器地址无效"
return false
}
guard !link.isEmpty else {
playlistImportError = "请先粘贴歌单链接"
return false
}
guard !isImportingPlaylist else { return false }
isImportingPlaylist = true
playlistImportError = nil
defer { isImportingPlaylist = false }
do {
let result: PlaylistParseResult
if isStandalone {
result = try await LocalBackend.shared.parsePlaylist(url: link)
} else if let base = baseURL {
result = try await api.parsePlaylist(base: base, url: link)
} else {
playlistImportError = "服务器地址无效"
return false
}
if Task.isCancelled { return false }
guard !result.tracks.isEmpty else {
playlistImportError = "歌单中没有可读取的曲目"
return false
}
searchTask?.cancel()
searchTask = nil
resolveTask?.cancel()
resolveTask = nil
resolvingTrackToken = nil
searchError = nil
isSearching = false
activeSourceIDs = []
let imported = result.tracks.enumerated().map { index, item in
Track(playlistItem: item, index: index)
}
tracks = imported
searchGroups = []
hasSearched = true
let title = (result.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
let display = title.isEmpty ? "歌单" : "「\(title)」"
searchStatus = "\(display)共 \(imported.count) 首 · 点歌曲自动匹配音源播放"
toastMessage("已导入歌单\(display)")
return true
} catch {
if Task.isCancelled { return false }
playlistImportError = Self.describe(error)
return false
}
}
private func resolveAndPlay(_ placeholder: Track) {
if isStandalone {
if let offline = DownloadStore.shared.offlineTrack(for: placeholder), DownloadStore.shared.localFileURL(for: placeholder) != nil {
if let idx = tracks.firstIndex(where: { $0.token == placeholder.token }) {
tracks[idx] = offline
}
searchError = nil
searchStatus = tracks.isEmpty ? "" : "共 \(tracks.count) 首"
play(offline)
return
}
resolveAndPlayLocal(placeholder)
return
}
guard let base = baseURL else {
toastMessage("服务器地址无效")
return
}
guard resolveTask == nil else {
toastMessage("正在匹配上一首，请稍候")
return
}
resolvingTrackToken = placeholder.token
searchError = nil
searchStatus = "正在匹配《\(placeholder.songName)》…"
let keyword = "\(placeholder.songName) \(placeholder.singers)"
.trimmingCharacters(in: .whitespacesAndNewlines)
let srcs = orderedSelectedSourceIDs()
let target = TrackIdentity(track: placeholder)
resolveTask = Task { [weak self] in
guard let self else { return }
defer {
self.resolveTask = nil
self.resolvingTrackToken = nil
}
var candidates: [Track] = []
do {
let stream = self.api.search(base: base, keyword: keyword, sources: srcs)
for try await event in stream {
if Task.isCancelled { return }
if case .result(let candidate) = event {
candidates.append(candidate)
}
}
} catch {
if Task.isCancelled { return }
if candidates.isEmpty {
self.finishResolveFailure(placeholder: placeholder, message: "匹配《\(placeholder.songName)》失败：\(Self.describe(error))")
return
}
}
if Task.isCancelled { return }
do {
let chosen = try TrackResolver.pickRemote(candidates: candidates, target: target, sourcePriority: SourceHealthCenter.shared.priorityOrder())
self.finishResolvedPlayback(placeholder: placeholder, chosen: chosen)
} catch {
self.finishResolveFailure(placeholder: placeholder, message: Self.describeResolveError(error))
}
}
}
private func resolveAndPlayLocal(_ placeholder: Track) {
guard resolveTask == nil else {
toastMessage("正在匹配上一首，请稍候")
return
}
resolvingTrackToken = placeholder.token
searchError = nil
searchStatus = "正在匹配《\(placeholder.songName)》…"
let target = TrackIdentity(track: placeholder)
let priority = orderedSelectedSourceIDs()
let quality = preferredQuality
resolveTask = Task { [weak self] in
guard let self else { return }
defer {
self.resolveTask = nil
self.resolvingTrackToken = nil
}
do {
let outcome = try await TrackResolver.resolveLocal(target: target, sourcePriority: priority, quality: quality)
if Task.isCancelled { return }
self.finishResolvedPlayback(placeholder: placeholder, chosen: outcome.track)
} catch {
if Task.isCancelled { return }
self.finishResolveFailure(placeholder: placeholder, message: Self.describeResolveError(error))
}
}
}
private func finishResolvedPlayback(placeholder: Track, chosen: Track) {
if let idx = self.tracks.firstIndex(where: { $0.token == placeholder.token }) {
self.tracks[idx] = chosen
}
self.searchError = nil
self.searchStatus = self.tracks.isEmpty ? "" : "共 \(self.tracks.count) 首"
self.play(chosen)
}
private func finishResolveFailure(placeholder: Track, message: String) {
self.searchStatus = self.tracks.isEmpty ? "" : "共 \(self.tracks.count) 首"
self.searchError = message
self.toastMessage(message)
}
private static func describeResolveError(_ error: Error) -> String {
if let resolveError = error as? TrackResolveError {
return resolveError.errorDescription ?? "未找到严格匹配音源"
}
return describe(error)
}
private func handle(_ event: SearchEvent) {
switch event {
case .result(let track):
tracks.append(track)
searchStatus = "已找到 \(tracks.count) 首…"
case .sourceStart(let id):
activeSourceIDs.insert(id)
case .sourceDone(let id):
activeSourceIDs.remove(id)
case .sourceError(let id, _):
activeSourceIDs.remove(id)
case .done(let count):
searchStatus = count > 0 ? "共 \(count) 首" : "没有找到结果"
}
}
func select(_ track: Track) {
if track.isPlaylistPlaceholder {
resolveAndPlay(track)
return
}
if currentTrack?.token == track.token {
togglePlayPause()
} else {
play(track)
}
}
private func playOrResolve(_ track: Track) {
if track.isPlaylistPlaceholder {
resolveAndPlay(track)
} else {
play(track)
}
}
func play(_ track: Track) {
if isStandalone {
playLocal(track)
return
}
isOfflineFilePlayback = false
guard let base = baseURL else {
toastMessage("服务器地址无效")
return
}
configureAudioSession()
recoveryTask?.cancel()
recoveryTask = nil
recoveryInFlight = false
recoveryAttempts = 0
recoveryGeneration += 1
currentTrack = track
currentToken = track.token
currentQualityLabel = track.qualityLabel.isEmpty
? (track.lossless ? "无损" : track.ext.uppercased())
: track.qualityLabel
playbackError = nil
currentTime = 0
duration = 0
lyrics = []
currentLyricIndex = -1
loadLyrics(token: track.token)
loadArtwork(track: track)
stream(token: track.token, url: base.appendingPathComponent("api/stream/\(track.token)"), startAt: 0, play: true)
updateNowPlaying()
}
private func playLocal(_ track: Track) {
configureAudioSession()
localStreamTask?.cancel()
localStreamTask = nil
recoveryTask?.cancel()
recoveryTask = nil
recoveryInFlight = false
recoveryAttempts = 0
recoveryGeneration += 1
isOfflineFilePlayback = false
if track.token.hasPrefix(LocalFileLibrary.tokenPrefix) {
if let fileURL = LocalFileLibrary.shared.fileURL(forTrackToken: track.token) {
isOfflineFilePlayback = true
applyLocalTrack(track)
loadLyrics(token: track.token, offlineLyric: localFileLyric(token: track.token))
loadArtwork(track: track)
stream(token: track.token, url: fileURL, startAt: 0, play: true)
updateNowPlaying()
return
}
}
if let offline = DownloadStore.shared.offlineTrack(for: track), let fileURL = DownloadStore.shared.localFileURL(for: track) {
isOfflineFilePlayback = true
applyLocalTrack(offline)
loadLyrics(token: offline.token, offlineLyric: DownloadStore.shared.lyricText(for: track))
loadArtwork(track: offline)
stream(token: offline.token, url: fileURL, startAt: 0, play: true)
updateNowPlaying()
return
}
applyLocalTrack(track)
loadLyrics(token: track.token)
loadArtwork(track: track)
startLocalStream(token: track.token, startAt: 0, play: true)
updateNowPlaying()
}
private func localFileLyric(token: String) -> String? {
guard token.hasPrefix(LocalFileLibrary.tokenPrefix) else { return nil }
let id = String(token.dropFirst(LocalFileLibrary.tokenPrefix.count))
guard let item = LocalFileLibrary.shared.items.first(where: { $0.id == id }) else { return nil }
return LocalFileLibrary.shared.lyricText(for: item)
}
private func applyLocalTrack(_ track: Track) {
currentTrack = track
currentToken = track.token
currentQualityLabel = track.qualityLabel.isEmpty
? (track.lossless ? "无损" : track.ext.uppercased())
: track.qualityLabel
playbackError = nil
currentTime = 0
duration = 0
lyrics = []
currentLyricIndex = -1
}
private func startLocalStream(token: String, startAt: Double, play shouldPlay: Bool) {
isOfflineFilePlayback = false
localStreamTask?.cancel()
wantsToPlay = shouldPlay
isBuffering = true
playbackError = nil
let quality = preferredQuality
localStreamTask = Task { [weak self] in
guard let self else { return }
do {
let resolved = try await LocalBackend.shared.resolve(token: token, quality: quality)
if Task.isCancelled { return }
guard self.currentToken == token else { return }
self.recoveryInFlight = false
self.currentQualityLabel = resolved.qualityLabel
if let message = resolved.message, !message.isEmpty {
self.toastMessage(message)
}
guard let url = LocalBackend.shared.streamURL(for: token) else {
throw LocalBackendError.message("本地播放代理尚未就绪")
}
self.stream(token: token, url: url, startAt: startAt, play: shouldPlay)
} catch {
if Task.isCancelled { return }
guard self.currentToken == token else { return }
self.recoveryInFlight = false
self.isBuffering = false
self.isPlaying = false
let message = LocalBackend.message(for: error)
self.playbackError = message
self.toastMessage("播放失败：\(message)")
}
}
}
private func stream(token: String, url: URL, startAt: Double, play shouldPlay: Bool) {
wantsToPlay = shouldPlay
let item = AVPlayerItem(url: url)
installAudioTap?(item) { }
if player == nil {
player = AVPlayer()
player?.automaticallyWaitsToMinimizeStalling = true
player?.volume = volume
attachTimeObserver()
}
statusCancellable = item.publisher(for: \.status)
.receive(on: RunLoop.main)
.sink { [weak self] status in
guard let self else { return }
switch status {
case .readyToPlay:
self.playbackError = nil
self.recoveryAttempts = 0
self.recoveryInFlight = false
if startAt > 0.5 {
let target = CMTime(seconds: startAt, preferredTimescale: 600)
self.player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
}
if shouldPlay { self.player?.play() }
case .failed:
let msg = item.error?.localizedDescription ?? "音频加载失败"
self.playbackError = msg
self.toastMessage("播放失败：\(msg)")
self.isBuffering = false
self.isPlaying = false
if self.currentToken == token, self.canAttemptRecovery, !self.isOfflineFilePlayback {
if self.isStandalone {
self.recoverLocalCurrent()
} else {
self.recoverCurrentTrack(reason: "音频链接已失效，正在自动重新搜索续播…")
}
}
default:
break
}
}
timeControlCancellable = player?.publisher(for: \.timeControlStatus)
.receive(on: RunLoop.main)
.sink { [weak self] status in
guard let self else { return }
switch status {
case .playing:
self.isPlaying = true
self.isBuffering = false
case .waitingToPlayAtSpecifiedRate:
self.isPlaying = true
self.isBuffering = true
default:
self.isPlaying = false
self.isBuffering = false
}
self.updateNowPlaying()
}
if let old = endObserver {
NotificationCenter.default.removeObserver(old)
}
endObserver = NotificationCenter.default.addObserver(
forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
) { [weak self] _ in
Task { @MainActor in
self?.handleTrackEnded()
}
}
player?.replaceCurrentItem(with: item)
isBuffering = true
currentTime = startAt
}
private func attachTimeObserver() {
guard let player else { return }
let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
Task { @MainActor in
guard let self else { return }
let t = time.seconds
if t.isFinite {
self.currentTime = max(0, t)
}
if let d = self.player?.currentItem?.duration.seconds, d.isFinite, d > 0 {
self.duration = d
}
self.updateLyricIndex()
if Date().timeIntervalSince(self.lastNowPlayingPush) > 1.0 {
self.updateNowPlaying()
}
}
}
}
func togglePlayPause() {
guard let player, player.currentItem != nil else {
if let first = tracks.first { playOrResolve(first) }
return
}
if player.timeControlStatus == .paused {
configureAudioSession()
wantsToPlay = true
player.play()
} else {
pause()
}
}
func pause() {
wantsToPlay = false
player?.pause()
}
private func resumeIfNeeded() {
if let player, player.currentItem != nil {
configureAudioSession()
wantsToPlay = true
player.play()
} else if let first = tracks.first {
playOrResolve(first)
}
}
func next() {
guard let current = currentTrack else { return }
guard let idx = tracks.firstIndex(where: { $0.token == current.token }) else { return }
if shuffleEnabled && tracks.count > 1 {
let choices = tracks.indices.filter { $0 != idx }
if let pick = choices.randomElement() {
playOrResolve(tracks[pick])
return
}
}
if idx + 1 < tracks.count {
playOrResolve(tracks[idx + 1])
} else if repeatMode == 1, let first = tracks.first {
playOrResolve(first)
} else {
toastMessage("已经是最后一首")
}
}
func previous() {
if currentTime > 3 {
seek(to: 0)
return
}
guard let current = currentTrack,
let idx = tracks.firstIndex(where: { $0.token == current.token }) else {
seek(to: 0)
return
}
if shuffleEnabled && tracks.count > 1 {
let choices = tracks.indices.filter { $0 != idx }
if let pick = choices.randomElement() {
playOrResolve(tracks[pick])
return
}
}
if idx > 0 {
playOrResolve(tracks[idx - 1])
} else if repeatMode == 1, let last = tracks.last {
playOrResolve(last)
} else {
seek(to: 0)
}
}
func seek(to time: Double) {
guard let player else { return }
let upper = duration > 0 ? duration : time
let clamped = max(0, min(time, upper))
player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
currentTime = clamped
updateLyricIndex()
updateNowPlaying()
}
private func handleTrackEnded() {
if repeatMode == 2 {
seek(to: 0)
wantsToPlay = true
player?.play()
return
}
guard let current = currentTrack,
let idx = tracks.firstIndex(where: { $0.token == current.token }) else {
isPlaying = false
wantsToPlay = false
player?.pause()
updateNowPlaying()
return
}
if shuffleEnabled && tracks.count > 1 {
let choices = tracks.indices.filter { $0 != idx }
if let pick = choices.randomElement() {
playOrResolve(tracks[pick])
return
}
}
if idx + 1 < tracks.count {
playOrResolve(tracks[idx + 1])
} else if repeatMode == 1, let first = tracks.first {
playOrResolve(first)
} else {
isPlaying = false
wantsToPlay = false
player?.pause()
updateNowPlaying()
}
}
func changeQuality(_ quality: String) {
guard !isOfflineFilePlayback else {
toastMessage("离线 / 本地文件播放暂不支持切换音质")
return
}
preferredQuality = quality
guard let token = currentToken else { return }
let position = currentTime
let wasPlaying = wantsToPlay || isPlaying || timeControlIsRunning
if isStandalone {
toastMessage("正在切换音质…")
startLocalStream(token: token, startAt: position, play: wasPlaying)
return
}
guard let base = baseURL else { return }
toastMessage("正在切换音质…")
Task { [weak self] in
guard let self else { return }
do {
let result = try await self.api.resolveQuality(base: base, token: token, quality: quality)
if let message = result.message, !message.isEmpty {
self.toastMessage("音质：\(message)")
}
let newToken = result.token.isEmpty ? token : result.token
self.currentToken = newToken
self.currentQualityLabel = result.qualityLabel ?? result.quality
self.stream(token: newToken, url: base.appendingPathComponent("api/stream/\(newToken)"), startAt: position, play: wasPlaying)
self.updateNowPlaying()
} catch {
if let apiError = error as? APIError, case .badResponse(404) = apiError {
self.recoverCurrentTrack(reason: "音频链接已失效，正在自动重新搜索续播…")
} else {
self.toastMessage("音质切换失败：\(Self.describe(error))")
}
}
}
}
func toggleShuffle() {
shuffleEnabled.toggle()
}
func cycleRepeat() {
repeatMode = (repeatMode + 1) % 3
}
private var timeControlIsRunning: Bool {
guard let player else { return false }
return player.timeControlStatus != .paused
}
private func loadLyrics(token: String, offlineLyric: String? = nil) {
lyricTask?.cancel()
lyrics = []
lyricsLoading = true
currentLyricIndex = -1
if let offlineLyric, !offlineLyric.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
self.lyrics = LyricsParser.parse(offlineLyric)
self.lyricsLoading = false
self.updateLyricIndex()
return
}
let standalone = isStandalone
let base = baseURL
lyricTask = Task { [weak self] in
guard let self else { return }
let text: String
if standalone {
text = await LocalBackend.shared.lyric(token: token)
} else if let base {
text = (try? await self.api.lyric(base: base, token: token)) ?? ""
} else {
text = ""
}
if Task.isCancelled { return }
self.lyrics = LyricsParser.parse(text)
self.lyricsLoading = false
self.updateLyricIndex()
}
}
private func updateLyricIndex() {
guard !lyrics.isEmpty else { return }
let t = currentTime + 0.2
var idx = -1
for (i, line) in lyrics.enumerated() {
if line.time <= t { idx = i } else { break }
}
if idx != currentLyricIndex {
currentLyricIndex = idx
}
}
func coverURL(for track: Track) -> URL? {
if isStandalone {
if track.isPlaylistPlaceholder || track.token.hasPrefix("offline-") || track.token.hasPrefix(LocalFileLibrary.tokenPrefix) {
if track.coverURL.isEmpty { return nil }
return URL(string: track.coverURL)
}
return LocalBackend.shared.coverURL(for: track.token) ?? URL(string: track.coverURL)
}
guard !track.coverURL.isEmpty, let base = baseURL else { return nil }
return base.appendingPathComponent("api/cover/\(track.token)")
}
private func loadArtwork(track: Track) {
artworkTask?.cancel()
nowPlayingArtwork = nil
guard let url = coverURL(for: track) else {
updateNowPlaying()
return
}
artworkTask = Task { [weak self] in
guard let self else { return }
guard let (data, _) = try? await URLSession.shared.data(from: url),
let image = UIImage(data: data) else { return }
if Task.isCancelled { return }
self.nowPlayingArtwork = image
self.updateNowPlaying()
}
}
private func updateNowPlaying() {
lastNowPlayingPush = Date()
guard let track = currentTrack else {
MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
return
}
var info: [String: Any] = [
MPMediaItemPropertyTitle: track.songName,
MPMediaItemPropertyArtist: track.singers,
MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
MPMediaItemPropertyPlaybackDuration: duration,
MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
]
if !track.album.isEmpty {
info[MPMediaItemPropertyAlbumTitle] = track.album
}
if let art = nowPlayingArtwork {
info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
}
MPNowPlayingInfoCenter.default().nowPlayingInfo = info
}
private func configureAudioSession() {
let session = AVAudioSession.sharedInstance()
try? session.setCategory(.playback, mode: .default, options: [])
try? session.setActive(true)
}
private func setupInterruptionObserver() {
interruptionObserver = NotificationCenter.default.addObserver(
forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
) { [weak self] note in
guard let info = note.userInfo,
let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
Task { @MainActor in
guard let self else { return }
if type == .ended {
if let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt {
let opts = AVAudioSession.InterruptionOptions(rawValue: optRaw)
if opts.contains(.shouldResume) {
self.configureAudioSession()
self.wantsToPlay = true
self.player?.play()
}
}
}
}
}
}
private func setupRemoteCommands() {
let center = MPRemoteCommandCenter.shared()
center.playCommand.addTarget { [weak self] _ in
Task { @MainActor in self?.resumeIfNeeded() }
return .success
}
center.pauseCommand.addTarget { [weak self] _ in
Task { @MainActor in self?.pause() }
return .success
}
center.togglePlayPauseCommand.addTarget { [weak self] _ in
Task { @MainActor in self?.togglePlayPause() }
return .success
}
center.nextTrackCommand.addTarget { [weak self] _ in
Task { @MainActor in self?.next() }
return .success
}
center.previousTrackCommand.addTarget { [weak self] _ in
Task { @MainActor in self?.previous() }
return .success
}
center.changePlaybackPositionCommand.addTarget { [weak self] event in
guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
Task { @MainActor in self?.seek(to: pos.positionTime) }
return .success
}
}
private var canAttemptRecovery: Bool {
if case .offline = connection { return false }
return true
}
private func recoverCurrentTrack(reason: String) {
guard let base = baseURL, let target = currentTrack else { return }
guard !recoveryInFlight, recoveryTask == nil else { return }
guard recoveryAttempts < 2 else {
isBuffering = false
isPlaying = false
playbackError = "自动续播多次失败，请重新搜索。"
return
}
recoveryAttempts += 1
recoveryInFlight = true
recoveryGeneration += 1
let generation = recoveryGeneration
let resumeAt = currentTime
let targetToken = target.token
playbackError = nil
isBuffering = true
toastMessage(reason)
var srcs = sources.map { $0.id }.filter { selectedSourceIDs.contains($0) }
if srcs.isEmpty { srcs = sources.map { $0.id } }
if srcs.isEmpty { srcs = ["MiguMusicClient", "NeteaseMusicClient", "KuwoMusicClient", "QQMusicClient"] }
let keyword = "\(target.songName) \(target.singers)".trimmingCharacters(in: .whitespacesAndNewlines)
recoveryTask = Task { [weak self] in
guard let self else { return }
defer {
if self.recoveryGeneration == generation {
self.recoveryInFlight = false
self.recoveryTask = nil
}
}
var replacement: Track?
do {
let stream = self.api.search(base: base, keyword: keyword, sources: srcs)
for try await event in stream {
if Task.isCancelled { return }
if case .result(let candidate) = event, Self.matches(candidate, target: target) {
replacement = candidate
break
}
}
} catch {
if Task.isCancelled { return }
}
if Task.isCancelled { return }
guard self.recoveryGeneration == generation, self.currentTrack?.token == targetToken else { return }
guard let replacement else {
self.isBuffering = false
self.isPlaying = false
self.playbackError = "后端已重启或链接失效，未能自动找到《\(target.songName)》的新链接，请重新搜索。"
self.toastMessage("自动续播失败，请重新搜索")
return
}
if let idx = self.tracks.firstIndex(where: { $0.token == targetToken }) {
self.tracks[idx] = replacement
}
self.currentTrack = replacement
self.currentToken = replacement.token
self.currentQualityLabel = replacement.qualityLabel.isEmpty
? (replacement.lossless ? "无损" : replacement.ext.uppercased())
: replacement.qualityLabel
self.currentTime = resumeAt
self.playbackError = nil
self.loadLyrics(token: replacement.token)
self.loadArtwork(track: replacement)
self.stream(token: replacement.token, url: base.appendingPathComponent("api/stream/\(replacement.token)"), startAt: resumeAt, play: self.wantsToPlay)
self.updateNowPlaying()
}
}
private func recoverLocalCurrent() {
guard !isOfflineFilePlayback else { return }
guard let token = currentToken else { return }
guard !recoveryInFlight else { return }
guard recoveryAttempts < 2 else {
isBuffering = false
isPlaying = false
playbackError = "内置音源多次获取播放地址失败，请换一个音源或稍后重试。"
return
}
recoveryAttempts += 1
recoveryInFlight = true
let resumeAt = currentTime
toastMessage("播放链接已失效，正在自动重新获取…")
startLocalStream(token: token, startAt: resumeAt, play: wantsToPlay)
}
private static func normalized(_ text: String) -> String {
String(text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation })
}
private static func matches(_ candidate: Track, target: Track) -> Bool {
let cn = normalized(candidate.songName)
let tn = normalized(target.songName)
guard !cn.isEmpty, cn == tn else { return false }
let ca = normalized(candidate.singers)
let ta = normalized(target.singers)
if ca.isEmpty || ta.isEmpty { return true }
if ca.contains(ta) || ta.contains(ca) { return true }
let separators = CharacterSet(charactersIn: "/、,&，;；")
let parts = target.singers.components(separatedBy: separators)
.map { normalized($0) }
.filter { !$0.isEmpty }
return parts.contains { ca.contains($0) }
}
func toastMessage(_ message: String) {
toast = message
toastTask?.cancel()
toastTask = Task { [weak self] in
try? await Task.sleep(nanoseconds: 2_600_000_000)
if Task.isCancelled { return }
self?.toast = nil
}
}
static func describe(_ error: Error) -> String {
if let apiError = error as? APIError {
return apiError.errorDescription ?? "请求失败"
}
let ns = error as NSError
if ns.domain == NSURLErrorDomain {
switch ns.code {
case NSURLErrorCannotConnectToHost,
NSURLErrorConnectionLost,
NSURLErrorTimedOut,
NSURLErrorCannotFindHost,
NSURLErrorNotConnectedToInternet:
return "无法连接服务器：请确认电脑上的觅声后端已启动，且手机与电脑在同一 Wi-Fi"
default:
break
}
}
return error.localizedDescription
}
}
