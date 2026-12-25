import SwiftUI
struct RootView: View {
@EnvironmentObject var store: PlayerStore
@EnvironmentObject var library: PlaylistLibraryStore
@EnvironmentObject var downloads: DownloadStore
@EnvironmentObject var daily: QQDailyService
@EnvironmentObject var localFiles: LocalFileLibrary
@State private var showSettings = false
@State private var showPlaylistImport = false
@State private var showDownloads = false
@State private var showDaily = false
@State private var showPlaylistTools = false
@State private var showLocalFiles = false
@State private var showSourceHealth = false
@State private var showSourceRules = false
@State private var showSync = false
@FocusState private var searchFocused: Bool
var body: some View {
ZStack {
Theme.background
VStack(spacing: 0) {
header
searchBar
sourceChips
statusLine
content
}
}
.safeAreaInset(edge: .bottom, spacing: 0) {
if store.currentTrack != nil {
MiniPlayerView()
.padding(.horizontal, 14)
.padding(.bottom, 6)
.transition(.move(edge: .bottom).combined(with: .opacity))
}
}
.animation(.spring(response: 0.38, dampingFraction: 0.85), value: store.currentTrack?.token)
.animation(.easeInOut(duration: 0.22), value: store.toast)
.sheet(isPresented: $showSettings) {
SettingsView()
.environmentObject(store)
}
.sheet(isPresented: $showPlaylistImport) {
PlaylistImportView()
.environmentObject(store)
.environmentObject(library)
.environmentObject(downloads)
}
.sheet(isPresented: $showDownloads) {
DownloadsView()
.environmentObject(store)
.environmentObject(downloads)
}
.sheet(isPresented: $showDaily) {
QQDailyView()
.environmentObject(store)
.environmentObject(library)
.environmentObject(daily)
}
.sheet(isPresented: $showPlaylistTools) {
PlaylistToolsView()
.environmentObject(store)
.environmentObject(library)
.environmentObject(downloads)
}
.sheet(isPresented: $showLocalFiles) {
LocalFilesView()
.environmentObject(store)
.environmentObject(localFiles)
}
.sheet(isPresented: $showSourceHealth) {
SourceHealthView()
.environmentObject(store)
}
.sheet(isPresented: $showSourceRules) {
SourceUpdateView()
.environmentObject(store)
}
.sheet(isPresented: $showSync) {
SyncView()
.environmentObject(store)
.environmentObject(library)
}
.fullScreenCover(isPresented: $store.showNowPlaying) {
NowPlayingView()
.environmentObject(store)
}
.overlay(alignment: .top) { toastView }
}
private var header: some View {
HStack(alignment: .center, spacing: 10) {
VStack(alignment: .leading, spacing: 2) {
HStack(spacing: 7) {
Image(systemName: "waveform.path")
.font(.system(size: 17, weight: .bold))
.foregroundStyle(Theme.accent)
Text("觅声")
.font(.system(size: 28, weight: .heavy, design: .rounded))
.foregroundStyle(Theme.text)
}
Text("MISHENG · 随身音源")
.font(.system(size: 10, weight: .semibold, design: .rounded))
.tracking(1.6)
.foregroundStyle(Theme.subtext.opacity(0.8))
}
Spacer()
connectionPill
Button {
showDownloads = true
} label: {
Image(systemName: "arrow.down.circle")
.font(.system(size: 16, weight: .semibold))
.foregroundStyle(Theme.text.opacity(0.9))
.frame(width: 38, height: 38)
.glassCard(cornerRadius: 19)
}
.buttonStyle(.plain)
moreMenu
Button {
showSettings = true
} label: {
Image(systemName: "gearshape.fill")
.font(.system(size: 16, weight: .semibold))
.foregroundStyle(Theme.text.opacity(0.9))
.frame(width: 38, height: 38)
.glassCard(cornerRadius: 19)
}
.buttonStyle(.plain)
}
.padding(.horizontal, 18)
.padding(.top, 8)
.padding(.bottom, 12)
}
private var moreMenu: some View {
Menu {
Button { showDaily = true } label: { Label("QQ 日推", systemImage: "calendar.badge.clock") }
Button { showPlaylistImport = true } label: { Label("导入歌单 / 同步", systemImage: "square.and.arrow.down") }
Button { showPlaylistTools = true } label: { Label("歌单管理", systemImage: "music.note.list") }
Button { showLocalFiles = true } label: { Label("本地文件", systemImage: "folder") }
Divider()
Button { showSourceHealth = true } label: { Label("音源健康与优先级", systemImage: "waveform.path.ecg") }
Button { showSourceRules = true } label: { Label("音源规则热更新", systemImage: "arrow.triangle.2.circlepath") }
Button { showSync = true } label: { Label("云端双向同步", systemImage: "icloud") }
} label: {
Image(systemName: "ellipsis.circle")
.font(.system(size: 16, weight: .semibold))
.foregroundStyle(Theme.text.opacity(0.9))
.frame(width: 38, height: 38)
.glassCard(cornerRadius: 19)
}
.buttonStyle(.plain)
}
private var connectionPill: some View {
Button {
store.refreshConnection()
} label: {
HStack(spacing: 5) {
Circle().fill(statusColor).frame(width: 7, height: 7)
Text(statusText)
.font(.system(size: 11, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.subtext)
}
.padding(.horizontal, 10)
.padding(.vertical, 6)
.background(Capsule().fill(Color.white.opacity(0.06)))
.overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
}
.buttonStyle(.plain)
}
private var statusColor: Color {
switch store.connection {
case .online: return .green
case .checking: return Theme.amber
case .offline: return .red
case .unknown: return Theme.subtext
}
}
private var statusText: String {
switch store.connection {
case .online: return store.isStandalone ? "独立运行" : "已连接"
case .checking: return store.isStandalone ? "启动中" : "连接中"
case .offline: return store.isStandalone ? "音源异常" : "未连接"
case .unknown: return "检测中"
}
}
private var searchBar: some View {
HStack(spacing: 10) {
Image(systemName: "magnifyingglass")
.font(.system(size: 16, weight: .semibold))
.foregroundStyle(Theme.amber.opacity(0.9))
TextField("", text: $store.query, prompt: Text("搜索歌曲、歌手、专辑…").foregroundStyle(Theme.subtext.opacity(0.7)))
.font(.system(size: 16, weight: .medium, design: .rounded))
.foregroundStyle(Theme.text)
.focused($searchFocused)
.submitLabel(.search)
.autocorrectionDisabled(true)
.textInputAutocapitalization(.never)
.onSubmit {
store.startSearch()
searchFocused = false
}
if !store.query.isEmpty {
Button {
store.query = ""
} label: {
Image(systemName: "xmark.circle.fill")
.foregroundStyle(Theme.subtext.opacity(0.7))
}
.buttonStyle(.plain)
}
if store.isSearching {
Button {
store.cancelSearch()
} label: {
Image(systemName: "stop.circle.fill")
.font(.system(size: 22))
.foregroundStyle(Theme.coral)
}
.buttonStyle(.plain)
} else {
Button {
store.startSearch()
searchFocused = false
} label: {
Text("搜索")
.font(.system(size: 14, weight: .bold, design: .rounded))
.foregroundStyle(Theme.ink)
.padding(.horizontal, 14)
.padding(.vertical, 8)
.background(Capsule().fill(Theme.accent))
}
.buttonStyle(.plain)
}
}
.padding(.leading, 16)
.padding(.trailing, 8)
.padding(.vertical, 8)
.glassCard(cornerRadius: 24)
.padding(.horizontal, 18)
}
private var sourceChips: some View {
ScrollView(.horizontal, showsIndicators: false) {
HStack(spacing: 8) {
if store.sources.isEmpty {
ForEach(["咪咕音乐", "网易云音乐", "酷我音乐", "QQ音乐"], id: \.self) { name in
chip(name, on: false, loading: false)
}
} else {
ForEach(store.sources) { src in
Button {
store.toggleSource(src.id)
} label: {
chip(src.label,
on: store.selectedSourceIDs.contains(src.id),
loading: store.activeSourceIDs.contains(src.id))
}
.buttonStyle(.plain)
}
}
}
.padding(.horizontal, 18)
.padding(.vertical, 2)
}
.padding(.top, 12)
}
private func chip(_ title: String, on: Bool, loading: Bool) -> some View {
HStack(spacing: 6) {
if loading {
ProgressView()
.controlSize(.mini)
.tint(Theme.amber)
} else {
Circle()
.fill(on ? Theme.amber : Theme.subtext.opacity(0.45))
.frame(width: 6, height: 6)
}
Text(title)
.font(.system(size: 12.5, weight: .semibold, design: .rounded))
}
.foregroundStyle(on ? Theme.text : Theme.subtext)
.padding(.horizontal, 12)
.padding(.vertical, 7)
.background(Capsule().fill(on ? Theme.amber.opacity(0.17) : Color.white.opacity(0.045)))
.overlay(Capsule().strokeBorder(on ? Theme.amber.opacity(0.45) : Theme.hairline, lineWidth: 1))
}
@ViewBuilder
private var statusLine: some View {
if let err = store.searchError {
Text(err)
.font(.system(size: 12, weight: .medium, design: .rounded))
.foregroundStyle(Color.red.opacity(0.9))
.frame(maxWidth: .infinity, alignment: .leading)
.padding(.horizontal, 22)
.padding(.top, 10)
} else if store.isSearching || !store.searchStatus.isEmpty {
HStack(spacing: 8) {
if store.isSearching {
ProgressView()
.controlSize(.small)
.tint(Theme.amber)
}
Text(store.searchStatus)
.font(.system(size: 12.5, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.subtext)
Spacer()
if store.isSearching && !store.activeSourceIDs.isEmpty {
Text("\(store.activeSourceIDs.count) 个音源搜索中")
.font(.system(size: 11, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext.opacity(0.75))
}
}
.padding(.horizontal, 22)
.padding(.top, 10)
}
}
@ViewBuilder
private var content: some View {
if store.tracks.isEmpty && !store.hasSearched {
emptyState
} else if store.tracks.isEmpty && store.hasSearched && !store.isSearching {
noResultState
} else {
ScrollView {
LazyVStack(spacing: 10) {
if !store.displayGroups.isEmpty {
ForEach(store.displayGroups) { group in
SearchResultRow(group: group)
}
} else {
ForEach(store.tracks) { track in
TrackRow(track: track,
isCurrent: store.currentTrack?.token == track.token,
isPlaying: store.isPlaying && store.currentTrack?.token == track.token)
.onTapGesture {
searchFocused = false
store.select(track)
}
}
}
}
.padding(.horizontal, 14)
.padding(.top, 14)
.padding(.bottom, 24)
}
.scrollDismissesKeyboard(.interactively)
}
}
private var emptyState: some View {
VStack(spacing: 14) {
Spacer()
ZStack {
Circle()
.fill(Theme.amber.opacity(0.14))
.frame(width: 108, height: 108)
Circle()
.strokeBorder(Theme.amber.opacity(0.35), lineWidth: 1)
.frame(width: 108, height: 108)
Image(systemName: "headphones")
.font(.system(size: 42, weight: .semibold))
.foregroundStyle(Theme.accent)
}
Text("想听点什么？")
.font(.system(size: 20, weight: .heavy, design: .rounded))
.foregroundStyle(Theme.text)
Text(store.isStandalone
? "无需电脑，打开即搜。\n内置咪咕 / 网易云 / 酷我 / QQ 直连，出门也能听歌。"
: "在电脑端 Folia 保持运行，\n手机和电脑连同一个 Wi-Fi，搜索后点击任意歌曲即可播放。")
.font(.system(size: 13, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext)
.multilineTextAlignment(.center)
.lineSpacing(4)
.padding(.horizontal, 34)
if case .offline(let msg) = store.connection {
Text(msg)
.font(.system(size: 12, weight: .semibold, design: .rounded))
.foregroundStyle(Color.red.opacity(0.9))
.multilineTextAlignment(.center)
.padding(.horizontal, 30)
.padding(.top, 4)
}
Spacer()
Spacer()
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
}
private var noResultState: some View {
VStack(spacing: 12) {
Spacer()
Image(systemName: "music.note.list")
.font(.system(size: 40, weight: .semibold))
.foregroundStyle(Theme.subtext.opacity(0.7))
Text("没有找到结果")
.font(.system(size: 18, weight: .bold, design: .rounded))
.foregroundStyle(Theme.text)
Text("换个关键词，或在上方启用更多音乐源。")
.font(.system(size: 13, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext)
Spacer()
Spacer()
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
}
@ViewBuilder
private var toastView: some View {
if let toast = store.toast {
Text(toast)
.font(.system(size: 13, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.text)
.multilineTextAlignment(.center)
.padding(.horizontal, 16)
.padding(.vertical, 10)
.glassCard(cornerRadius: 18)
.padding(.horizontal, 26)
.padding(.top, 6)
.transition(.move(edge: .top).combined(with: .opacity))
}
}
}
