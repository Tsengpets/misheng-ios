import SwiftUI
import WebKit
import UIKit
struct FoliaStageView: UIViewRepresentable {
@ObservedObject var store: PlayerStore
func makeCoordinator() -> Coordinator {
Coordinator(store: store)
}
func makeUIView(context: Context) -> WKWebView {
let config = WKWebViewConfiguration()
config.allowsInlineMediaPlayback = true
config.mediaTypesRequiringUserActionForPlayback = []
config.userContentController.add(context.coordinator, name: "folia")
let webView = WKWebView(frame: .zero, configuration: config)
webView.navigationDelegate = context.coordinator
webView.isOpaque = false
webView.backgroundColor = .clear
webView.scrollView.backgroundColor = .clear
webView.scrollView.isScrollEnabled = false
webView.scrollView.bounces = false
webView.scrollView.contentInsetAdjustmentBehavior = .never
webView.allowsBackForwardNavigationGestures = false
context.coordinator.webView = webView
if let url = Bundle.main.url(forResource: "player", withExtension: "html") {
webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
} else {
webView.loadHTMLString(Self.fallbackHTML, baseURL: nil)
}
return webView
}
func updateUIView(_ webView: WKWebView, context: Context) {
context.coordinator.push(store: store)
}
static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
uiView.configuration.userContentController.removeScriptMessageHandler(forName: "folia")
uiView.stopLoading()
}
static let fallbackHTML = """
<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;height:100%;background:#111;color:#fff;font-family:-apple-system,"PingFang SC";display:flex;align-items:center;justify-content:center;text-align:center}a{color:#d69a66}</style>
</head><body><div><h2>觅声</h2><p>播放舞台资源未找到</p></div></body></html>
"""
final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
private weak var store: PlayerStore?
weak var webView: WKWebView?
private var loaded = false
private var lastFullSignature = ""
private var lastTickSignature = ""
private var lastTickSent: CFAbsoluteTime = 0
private var coverCacheToken = ""
private var coverCacheDataURL = ""
init(store: PlayerStore) {
self.store = store
super.init()
}
func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
let body = message.body
Task { @MainActor in
self.handle(body: body)
}
}
func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
Task { @MainActor in
self.loaded = true
if let store = self.store {
self.push(store: store, force: true)
}
}
}
@MainActor
private func handle(body: Any) {
guard let dict = body as? [String: Any],
let action = dict["action"] as? String,
let store = store else { return }
switch action {
case "playPause":
store.togglePlayPause()
case "next":
store.next()
case "previous":
store.previous()
case "seek":
if let number = dict["value"] as? NSNumber {
store.seek(to: number.doubleValue)
}
case "quality":
if let quality = dict["value"] as? String {
store.changeQuality(quality)
}
case "toggleShuffle":
store.toggleShuffle()
case "setRepeat":
if let number = dict["value"] as? NSNumber {
store.repeatMode = max(0, min(2, number.intValue))
}
case "close":
store.showNowPlaying = false
default:
break
}
}
@MainActor
func push(store: PlayerStore, force: Bool = false) {
guard let webView, loaded else { return }
let now = CFAbsoluteTimeGetCurrent()
let track = store.currentTrack
let token = track?.token ?? ""
var coverDataURL = ""
if let image = store.artworkImage {
if coverCacheToken != token || coverCacheDataURL.isEmpty {
coverCacheDataURL = Self.coverDataURL(from: image)
coverCacheToken = token
}
coverDataURL = coverCacheDataURL
} else if coverCacheToken == token {
coverDataURL = coverCacheDataURL
}
let lyricsSig = "\(token)|\(store.lyrics.count)|\(store.lyrics.first?.time ?? 0)|\(store.lyrics.last?.time ?? 0)|\(store.lyrics.last?.text ?? "")|\(store.lyricsLoading ? "1" : "0")"
let fullSig = [
token,
track?.songName ?? "",
track?.singers ?? "",
store.currentQualityLabel,
store.preferredQuality,
store.shuffleEnabled ? "1" : "0",
"\(store.repeatMode)",
store.runMode.rawValue,
lyricsSig,
"\(coverDataURL.count)"
].joined(separator: "|")
let safeTime = store.currentTime.isFinite ? store.currentTime : 0
let safeDuration = store.duration.isFinite ? store.duration : 0
if force || fullSig != lastFullSignature {
lastFullSignature = fullSig
let trackDict: [String: Any] = [
"token": token,
"title": track?.songName ?? "未在播放",
"artist": track?.singers ?? "",
"album": track?.album ?? "",
"source": track?.sourceLabel ?? "",
"quality": store.currentQualityLabel,
"lossless": track?.lossless ?? false
]
let lyricsArray: [[String: Any]] = store.lyrics.map { line in
["t": line.time, "text": line.text]
}
let state: [String: Any] = [
"track": trackDict,
"playing": store.isPlaying,
"buffering": store.isBuffering,
"time": safeTime,
"duration": safeDuration,
"lyrics": lyricsArray,
"lyricIndex": store.currentLyricIndex,
"preferredQuality": store.preferredQuality,
"shuffle": store.shuffleEnabled,
"repeatMode": store.repeatMode,
"lyricsLoading": store.lyricsLoading,
"cover": coverDataURL
]
callJS(webView, "window.Folia && window.Folia.update(\(Self.jsonString(state)))")
lastTickSignature = ""
}
let tickSig = [
store.isPlaying ? "1" : "0",
store.isBuffering ? "1" : "0",
"\(Int(safeTime * 4))",
"\(store.currentLyricIndex)",
store.preferredQuality,
store.shuffleEnabled ? "1" : "0",
"\(store.repeatMode)",
"\(Int(safeDuration * 2))",
store.lyricsLoading ? "1" : "0"
].joined(separator: "|")
if tickSig != lastTickSignature && now - lastTickSent > 0.18 {
lastTickSignature = tickSig
lastTickSent = now
let tick: [String: Any] = [
"playing": store.isPlaying,
"buffering": store.isBuffering,
"time": safeTime,
"duration": safeDuration,
"lyricIndex": store.currentLyricIndex,
"preferredQuality": store.preferredQuality,
"shuffle": store.shuffleEnabled,
"repeatMode": store.repeatMode,
"lyricsLoading": store.lyricsLoading
]
callJS(webView, "window.Folia && window.Folia.tick(\(Self.jsonString(tick)))")
}
}
private func callJS(_ webView: WKWebView, _ script: String) {
webView.evaluateJavaScript(script, completionHandler: nil)
}
private static func jsonString(_ object: Any) -> String {
guard let data = try? JSONSerialization.data(withJSONObject: object, options: []),
let raw = String(data: data, encoding: .utf8) else {
return "{}"
}
return raw
.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
.replacingOccurrences(of: "\u{2029}", with: "\\u2029")
}
private static func coverDataURL(from image: UIImage) -> String {
let size = image.size
guard size.width > 0, size.height > 0 else { return "" }
let maxSide: CGFloat = 640
let ratio = min(1, maxSide / max(size.width, size.height))
let target = CGSize(width: size.width * ratio, height: size.height * ratio)
let renderer = UIGraphicsImageRenderer(size: target)
let resized = renderer.image { _ in
image.draw(in: CGRect(origin: .zero, size: target))
}
guard let data = resized.jpegData(compressionQuality: 0.78) else { return "" }
return "data:image/jpeg;base64," + data.base64EncodedString()
}
}
}
