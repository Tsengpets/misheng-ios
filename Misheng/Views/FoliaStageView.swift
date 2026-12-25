import SwiftUI
import WebKit
import UIKit
import Accelerate
import MediaToolbox
import AudioToolbox
import CoreMedia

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
context.coordinator.ensureHook()
context.coordinator.push(store: store)
}
static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
uiView.configuration.userContentController.removeScriptMessageHandler(forName: "folia")
uiView.stopLoading()
coordinator.teardown()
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
private var attachments: [ObjectIdentifier: AudioTapAttachment] = [:]
private var latestContext: SpectrumContext?
private var spectrumTimer: Timer?
private var lastSpectrumPush: CFAbsoluteTime = 0
private var lowPower = false
private var powerObserver: NSObjectProtocol?
private var thermalObserver: NSObjectProtocol?
private let settingsKey = "misheng.stage.settings.v1"
private var settings: [String: Any] = FoliaStageView.defaultStageSettings()
init(store: PlayerStore) {
self.store = store
super.init()
loadSettings()
ensureHook()
startObservers()
spectrumTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
Task { @MainActor in self?.pushSpectrum() }
}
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
self.refreshLowPower()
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
case "setVolume":
if let number = dict["value"] as? NSNumber {
let v = Float(max(0, min(1, number.doubleValue)))
store.volume = v
}
case "setSmartTransition":
if let number = dict["value"] as? NSNumber {
setSetting("smartTransition", value: number.boolValue)
}
case "setAudioEffect":
if let v = dict["value"] as? String {
setSetting("audioEffect", value: v)
}
case "setScene":
if let v = dict["value"] as? String {
setSetting("scene", value: v)
}
case "setLyricStyle":
if let v = dict["value"] as? String {
setSetting("lyricStyle", value: v)
}
case "setBgType":
if let v = dict["value"] as? String {
setSetting("bgType", value: v)
}
case "setTransparentBg":
if let number = dict["value"] as? NSNumber {
setSetting("transparentBg", value: number.boolValue)
}
case "setTheme":
let mode = dict["mode"] as? String ?? stringSetting("themeMode", "default")
let id = dict["id"] as? String ?? stringSetting("themeId", "")
let light = (dict["light"] as? NSNumber)?.boolValue ?? boolSetting("themeLight", false)
setSetting("themeMode", value: mode)
setSetting("themeId", value: id)
setSetting("themeLight", value: light)
case "generateAITheme":
generateAITheme()
case "playIndex":
if let number = dict["value"] as? NSNumber {
let idx = number.intValue
guard idx >= 0, idx < store.tracks.count else { return }
store.select(store.tracks[idx])
}
case "toast":
if let text = dict["text"] as? String, !text.isEmpty {
store.toastMessage(text)
}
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
let settingsSig = Self.jsonString(settings)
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
"\(coverDataURL.count)",
settingsSig,
String(format: "%.3f", store.volume),
lowPower ? "1" : "0"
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
"cover": coverDataURL,
"volume": Double(store.volume),
"smartTransition": boolSetting("smartTransition", true),
"audioEffect": stringSetting("audioEffect", "off"),
"scene": stringSetting("scene", "off"),
"lyricStyle": stringSetting("lyricStyle", "standard"),
"bgType": stringSetting("bgType", "fade"),
"transparentBg": boolSetting("transparentBg", false),
"themeMode": stringSetting("themeMode", "default"),
"themeId": stringSetting("themeId", ""),
"themeLight": boolSetting("themeLight", false),
"playlists": [] as [[String: Any]],
"queue": queueArray(store),
"currentIndex": currentIndex(store),
"lowPower": lowPower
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
"lyricsLoading": store.lyricsLoading,
"volume": Double(store.volume)
]
callJS(webView, "window.Folia && window.Folia.tick(\(Self.jsonString(tick)))")
}
}
@MainActor
private func pushSpectrum() {
guard let webView, loaded, let latest = latestContext else { return }
let now = CFAbsoluteTimeGetCurrent()
let interval: Double = lowPower ? 0.10 : 0.05
guard now - lastSpectrumPush >= interval else { return }
lastSpectrumPush = now
guard latest.context.snapshotDirty else { return }
let values = latest.context.snapshotValues().map { Double($0) }
callJS(webView, "window.Folia && window.Folia.spectrum(\(Self.jsonString(values)))")
}
@MainActor
private func refreshLowPower() {
let pi = ProcessInfo.processInfo
let degraded = pi.isLowPowerModeEnabled || pi.thermalState == .serious || pi.thermalState == .critical
guard degraded != lowPower else { return }
lowPower = degraded
guard let webView, loaded else { return }
callJS(webView, "window.Folia && window.Folia.setLowPower(\(degraded ? "true" : "false"))")
}
private func startObservers() {
let center = NotificationCenter.default
powerObserver = center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
Task { @MainActor in self?.refreshLowPower() }
}
thermalObserver = center.addObserver(forName: .NSProcessInfoThermalStateDidChange, object: nil, queue: .main) { [weak self] _ in
Task { @MainActor in self?.refreshLowPower() }
}
refreshLowPower()
}
private func ensureHook() {
guard let store = store else { return }
if store.installAudioTap == nil {
store.installAudioTap = { [weak self] item, completion in
self?.attachTap(to: item, completion: completion)
completion()
}
}
}
private func attachTap(to item: AVPlayerItem, completion: @escaping () -> Void) {
let context = SpectrumContext()
let attachment = AudioTapAttachment(context: context)
let retainedInfo = Unmanaged.passRetained(context).toOpaque()
let callbacks = MTAudioProcessingTapCallbacks(
version: kMTAudioProcessingTapCallbacksVersion_0,
clientInfo: retainedInfo,
init: { clientInfo, tap in
guard let clientInfo else { return }
let ctx = Unmanaged<SpectrumContext>.fromOpaque(clientInfo).takeUnretainedValue()
ctx.tapRef = tap
},
finalize: { clientInfo in
guard let clientInfo else { return }
Unmanaged<SpectrumContext>.fromOpaque(clientInfo).release()
},
prepare: { clientInfo, _, asbd in
guard let clientInfo, let asbd else { return }
let ctx = Unmanaged<SpectrumContext>.fromOpaque(clientInfo).takeUnretainedValue()
ctx.asbd = asbd.pointee
let rate = asbd.pointee.mSampleRate
ctx.sampleRate = rate > 0 ? Float(rate) : 44100
},
unprepare: { _ in },
process: { clientInfo, _, frames, _, _, bufferList in
guard let clientInfo, let bufferList else { return }
let ctx = Unmanaged<SpectrumContext>.fromOpaque(clientInfo).takeUnretainedValue()
ctx.process(bufferList: bufferList.pointee, frames: Int(frames))
}
)
var tapPtr: UnsafeMutablePointer<MTAudioProcessingTap>? = nil
let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlags_PreEffects, &tapPtr)
guard status == noErr, let tap = tapPtr else {
return
}
attachment.tap = tap
attachments[ObjectIdentifier(item)] = attachment
latestContext = context
item.asset.loadTracks(withMediaType: .audio) { [weak self, weak item] tracks, _ in
guard let self = self, let item = item, let track = tracks?.first else { return }
let params = AVMutableAudioMixInputParameters(track: track)
params.setAudioTapProcessor(tap)
let mix = AVMutableAudioMix()
mix.inputParameters = [params]
item.audioMix = mix
}
}
private func teardown() {
spectrumTimer?.invalidate()
spectrumTimer = nil
if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
store?.installAudioTap = nil
attachments.removeAll()
latestContext = nil
}
private func setSetting(_ key: String, value: Any) {
settings[key] = value
persistSettings()
}
private func persistSettings() {
guard let data = try? JSONSerialization.data(withJSONObject: settings, options: []) else { return }
UserDefaults.standard.set(data, forKey: settingsKey)
}
private func loadSettings() {
guard let data = UserDefaults.standard.data(forKey: settingsKey),
let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
for (k, v) in dict { settings[k] = v }
}
private func boolSetting(_ key: String, _ def: Bool) -> Bool {
(settings[key] as? NSNumber)?.boolValue ?? def
}
private func stringSetting(_ key: String, _ def: String) -> String {
settings[key] as? String ?? def
}
private func queueArray(_ store: PlayerStore) -> [[String: Any]] {
Array(store.tracks.prefix(100)).enumerated().map { idx, track in
["index": idx, "title": track.songName, "artist": track.singers]
}
}
private func currentIndex(_ store: PlayerStore) -> Int {
guard let token = store.currentTrack?.token else { return -1 }
return store.tracks.firstIndex(where: { $0.token == token }) ?? -1
}
@MainActor
private func generateAITheme() {
guard let image = store?.artworkImage else {
if let webView = webView {
callJS(webView, "window.Folia && window.Folia.toast(\"暂无封面可生成主题\")")
}
return
}
let palette = Self.averagePalette(from: image)
setSetting("themeMode", value: "ai")
setSetting("themeId", value: "ai-cover")
guard let webView = webView else { return }
callJS(webView, "window.Folia && window.Folia.aiTheme(\(Self.jsonString(["palette": palette])))")
}
private func callJS(_ webView: WKWebView, _ script: String) {
webView.evaluateJavaScript(script, completionHandler: nil)
}
private static func defaultStageSettings() -> [String: Any] {
[
"smartTransition": true,
"audioEffect": "off",
"scene": "off",
"lyricStyle": "standard",
"bgType": "fade",
"transparentBg": false,
"themeMode": "default",
"themeId": "",
"themeLight": false
]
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
private static func averagePalette(from image: UIImage) -> [String] {
guard let cg = image.cgImage else { return [] }
let w = 4, h = 4
let colorSpace = CGColorSpaceCreateDeviceRGB()
var pixels = [UInt8](repeating: 0, count: w * h * 4)
guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
for i in 0..<(w * h) {
r += CGFloat(pixels[i * 4]) / 255.0
g += CGFloat(pixels[i * 4 + 1]) / 255.0
b += CGFloat(pixels[i * 4 + 2]) / 255.0
}
let n = CGFloat(w * h)
r /= n; g /= n; b /= n
let avg = hexColor(r, g, b)
let light = hexColor(min(1, r * 1.15 + 0.08), min(1, g * 1.15 + 0.08), min(1, b * 1.15 + 0.08))
let dark = hexColor(r * 0.55, g * 0.55, b * 0.55)
return [avg, light, dark]
}
private static func hexColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> String {
let ri = Int(round(max(0, min(1, r)) * 255))
let gi = Int(round(max(0, min(1, g)) * 255))
let bi = Int(round(max(0, min(1, b)) * 255))
return String(format: "#%02X%02X%02X", ri, gi, bi)
}
}
final class AudioTapAttachment {
let context: SpectrumContext
var tap: UnsafeMutablePointer<MTAudioProcessingTap>?
init(context: SpectrumContext) {
self.context = context
}
}
final class SpectrumContext {
static let bandCount = 32
static let fftSize = 512
static let log2n: vDSP_Length = 9
private var fftSetup: vDSP_LFFTSetup?
private var realp: [Float]
private var imagp: [Float]
private var magnitudes: [Float]
private var bandValues: [Float]
private var bandMax: [Float]
private var window: [Float]
private var split: DSPSplitComplex
var asbd: AudioStreamBasicDescription?
var sampleRate: Float = 44100
var tapRef: UnsafeMutablePointer<MTAudioProcessingTap>?
var snapshotDirty = false
private var snapshot: [Float]
init() {
let n = SpectrumContext.fftSize
let bands = SpectrumContext.bandCount
realp = [Float](repeating: 0, count: n)
imagp = [Float](repeating: 0, count: n)
magnitudes = [Float](repeating: 0, count: n / 2)
bandValues = [Float](repeating: 0, count: bands)
bandMax = [Float](repeating: 0.01, count: bands)
snapshot = [Float](repeating: 0, count: bands)
window = [Float](repeating: 0, count: n)
split = DSPSplitComplex(realp: &realp, imagp: &imagp)
fftSetup = vDSP_create_fftsetup(SpectrumContext.log2n, FFTRadix(FFT_RADIX2))
for i in 0..<n {
window[i] = 0.5 - 0.5 * cos(2.0 * Float.pi * Float(i) / Float(n - 1))
}
}
deinit {
if let fftSetup {
vDSP_destroy_fftsetup(fftSetup)
}
}
func process(bufferList: AudioBufferList, frames: Int) {
guard fftSetup != nil, frames > 0 else { return }
let abl = UnsafeMutableAudioBufferListPointer(bufferList)
guard abl.count > 0, let data = abl[0].mData else { return }
let n = SpectrumContext.fftSize
let count = min(frames, n)
let formatID = asbd?.mFormatID ?? kAudioFormatLinearPCM
let bits = asbd?.mBitsPerChannel ?? 16
if formatID != kAudioFormatLinearPCM { return }
if bits == 32 {
let ptr = data.assumingMemoryBound(to: Float.self)
for i in 0..<count { realp[i] = ptr[i] }
} else if bits == 16 {
let ptr = data.assumingMemoryBound(to: Int16.self)
for i in 0..<count { realp[i] = Float(ptr[i]) / 32768.0 }
} else {
return
}
for i in count..<n { realp[i] = 0 }
vDSP_vmul(realp, 1, window, 1, &realp, 1, vDSP_Length(n))
split.realp = &realp
split.imagp = &imagp
vDSP_ctoz(realp, 2, &split, 1, vDSP_Length(n / 2))
vDSP_fft_zrip(fftSetup, &split, 1, SpectrumContext.log2n, FFTDirection(FFT_FORWARD))
vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(n / 2))
computeBands()
}
private func computeBands() {
let bands = SpectrumContext.bandCount
let binCount = SpectrumContext.fftSize / 2
let nyquist = sampleRate / 2 > 0 ? sampleRate / 2 : 22050
let lowFreq: Float = 30.0
let highFreq: Float = 16000.0
for b in 0..<bands {
let f0 = lowFreq * pow(highFreq / lowFreq, Float(b) / Float(bands))
let f1 = lowFreq * pow(highFreq / lowFreq, Float(b + 1) / Float(bands))
var i0 = Int(f0 / nyquist * Float(binCount))
var i1 = Int(f1 / nyquist * Float(binCount))
i0 = max(1, min(binCount - 1, i0))
i1 = max(i0 + 1, min(binCount, i1))
var sum: Float = 0
for i in i0..<i1 { sum += magnitudes[i] }
let avg = sum / Float(i1 - i0)
if avg > bandMax[b] {
bandMax[b] = avg
} else {
bandMax[b] *= 0.995
}
let denom = max(bandMax[b], 1e-6)
bandValues[b] = min(1, max(0, avg / denom))
}
for b in 0..<bands {
bandValues[b] = snapshot[b] * 0.45 + bandValues[b] * 0.55
}
snapshot = bandValues
snapshotDirty = true
}
func snapshotValues() -> [Float] {
snapshot
}
}
}
