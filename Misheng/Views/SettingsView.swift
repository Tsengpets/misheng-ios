import SwiftUI
struct SettingsView: View {
@EnvironmentObject var store: PlayerStore
@Environment(\.dismiss) private var dismiss
@State private var draftURL: String = ""
var body: some View {
ZStack {
Theme.background
ScrollView {
VStack(alignment: .leading, spacing: 16) {
HStack {
Text("设置")
.font(.system(size: 22, weight: .heavy, design: .rounded))
.foregroundStyle(Theme.text)
Spacer()
Button {
dismiss()
} label: {
Image(systemName: "xmark")
.font(.system(size: 13, weight: .bold))
.foregroundStyle(Theme.text)
.frame(width: 34, height: 34)
.glassCard(cornerRadius: 17)
}
.buttonStyle(.plain)
}
.padding(.top, 18)
modeSection
if store.isStandalone {
standaloneSection
} else {
serverSection
}
usageSection
aboutSection
}
.padding(.horizontal, 18)
.padding(.bottom, 30)
}
}
.presentationDetents([.large])
.presentationDragIndicator(.visible)
.presentationBackground(Theme.bgMid)
.onAppear {
draftURL = store.baseURLString
}
}
private var modeSection: some View {
VStack(alignment: .leading, spacing: 12) {
Label("运行模式", systemImage: "switch.2")
.font(.system(size: 13, weight: .bold, design: .rounded))
.foregroundStyle(Theme.amber)
Picker("运行模式", selection: Binding(
get: { store.runMode },
set: { store.runMode = $0 }
)) {
Text("独立运行").tag(RunMode.standalone)
Text("电脑后端").tag(RunMode.remote)
}
.pickerStyle(.segmented)
Text(store.isStandalone
? "音源搜索、播放解析、歌词、封面与歌单导入全部内置在 App 内，不依赖电脑，出门也能听歌。"
: "连接局域网或公网上的 Folia 觅声后端，可使用电脑端已登录的全部音源与解析能力。")
.font(.system(size: 12, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext)
.lineSpacing(3)
connectionRow
}
.padding(16)
.glassCard(cornerRadius: 22)
}
private var standaloneSection: some View {
VStack(alignment: .leading, spacing: 10) {
Label("内置音源 · 独立运行中", systemImage: "bolt.horizontal.circle")
.font(.system(size: 13, weight: .bold, design: .rounded))
.foregroundStyle(Theme.amber)
infoRow("音源", "咪咕音乐 · 网易云音乐 · 酷我音乐 · QQ音乐")
infoRow("播放", "App 内本地代理转发音频流，支持后台播放、锁屏控制、进度拖动与自动换链续播")
infoRow("歌单", "支持粘贴网易云音乐、QQ音乐公开歌单链接")
Text("网易云或 QQ 单曲外链受限时，会自动匹配同名的咪咕 / 酷我 / QQ 音源播放；音质与可用性取决于各平台公开接口。")
.font(.system(size: 11.5, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext.opacity(0.85))
.fixedSize(horizontal: false, vertical: true)
.padding(.top, 2)
}
.padding(16)
.glassCard(cornerRadius: 22)
}
private var serverSection: some View {
VStack(alignment: .leading, spacing: 12) {
Label("电脑端的觅声后端", systemImage: "desktopcomputer")
.font(.system(size: 13, weight: .bold, design: .rounded))
.foregroundStyle(Theme.amber)
Text("填写运行 Folia / 觅声后端的电脑地址，手机需与电脑连接同一 Wi-Fi。默认地址为本机局域网地址，也可以换成本机的域名或 Tunnel 地址（https）。")
.font(.system(size: 12.5, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext)
.lineSpacing(3)
TextField("", text: $draftURL, prompt: Text("http://192.168.1.8:5000").foregroundStyle(Theme.subtext.opacity(0.6)))
.font(.system(size: 15, weight: .semibold, design: .monospaced))
.foregroundStyle(Theme.text)
.keyboardType(.URL)
.textInputAutocapitalization(.never)
.autocorrectionDisabled(true)
.padding(.horizontal, 14)
.padding(.vertical, 12)
.background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
.overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
HStack(spacing: 10) {
Button {
store.applyServer(draftURL)
} label: {
Text("保存并连接")
.font(.system(size: 14, weight: .bold, design: .rounded))
.foregroundStyle(Theme.ink)
.padding(.horizontal, 16)
.padding(.vertical, 10)
.background(Capsule().fill(Theme.accent))
}
.buttonStyle(.plain)
Button {
draftURL = PlayerStore.defaultServer
store.applyServer(draftURL)
} label: {
Text("恢复默认")
.font(.system(size: 13, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.text)
.padding(.horizontal, 14)
.padding(.vertical, 10)
.background(Capsule().fill(Color.white.opacity(0.07)))
}
.buttonStyle(.plain)
}
connectionRow
}
.padding(16)
.glassCard(cornerRadius: 22)
}
@ViewBuilder
private var connectionRow: some View {
HStack(spacing: 8) {
switch store.connection {
case .checking:
ProgressView().controlSize(.mini).tint(Theme.amber)
Text("正在连接…")
.font(.system(size: 12.5, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.subtext)
case .online(let bootId):
Circle().fill(Color.green).frame(width: 8, height: 8)
Text(onlineText(bootId: bootId))
.font(.system(size: 12.5, weight: .semibold, design: .rounded))
.foregroundStyle(.green)
case .offline(let msg):
Circle().fill(Color.red).frame(width: 8, height: 8)
Text(msg)
.font(.system(size: 12.5, weight: .semibold, design: .rounded))
.foregroundStyle(Color.red.opacity(0.9))
.fixedSize(horizontal: false, vertical: true)
default:
Circle().fill(Theme.subtext).frame(width: 8, height: 8)
Text("未检测")
.font(.system(size: 12.5, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.subtext)
}
Spacer(minLength: 0)
}
}
private func onlineText(bootId: String) -> String {
if store.isStandalone { return "独立运行中 · 内置音源已就绪" }
if bootId.isEmpty { return "已连接觅声后端" }
if store.backendVersion.isEmpty { return "已连接 · 后端会话 \(bootId.prefix(8))" }
return "已连接 · 后端 v\(store.backendVersion) · 会话 \(bootId.prefix(8))"
}
private var usageSection: some View {
VStack(alignment: .leading, spacing: 12) {
Label("怎么用", systemImage: "list.number")
.font(.system(size: 13, weight: .bold, design: .rounded))
.foregroundStyle(Theme.amber)
if store.isStandalone {
step("1", "打开 App 后等待左上角状态显示「独立运行」，无需开启电脑")
step("2", "直接搜索歌曲或点击右上角歌单按钮粘贴网易云 / QQ 歌单链接")
step("3", "点击任意歌曲进入 Folia 风格播放舞台：巨幅歌词、动态几何背景、底部胶囊控制条")
step("4", "支持锁屏控制、后台播放、进度拖动、左右滑动切歌与音质切换")
step("5", "播放链接失效时会自动重新解析并接着播，跨网络也可使用")
Text("提示：独立模式依赖各音乐平台公开接口，若某首歌没有可用外链会提示并自动尝试同名音源。")
.font(.system(size: 11.5, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext.opacity(0.8))
.padding(.top, 2)
.fixedSize(horizontal: false, vertical: true)
} else {
step("1", "电脑上打开 Folia（会自动拉起觅声后端，并允许局域网访问）")
step("2", "确认 iPhone 和电脑连接在同一个 Wi-Fi")
step("3", "上方状态显示「已连接」后，回到首页搜索并点击歌曲播放")
step("4", "支持锁屏控制、后台播放、歌词同步和音质切换")
step("5", "电脑端重启或更新后端后，正在播放的歌曲会自动重新搜索并续播")
Text("注意：电脑后端模式下，电脑关机、休眠或离开同一 Wi-Fi 后将无法播放；可随时切回「独立运行」出门听歌。")
.font(.system(size: 11.5, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext.opacity(0.8))
.padding(.top, 2)
.fixedSize(horizontal: false, vertical: true)
}
}
.padding(16)
.glassCard(cornerRadius: 22)
}
private func step(_ index: String, _ text: String) -> some View {
HStack(alignment: .top, spacing: 10) {
Text(index)
.font(.system(size: 11, weight: .heavy, design: .rounded))
.foregroundStyle(Theme.ink)
.frame(width: 20, height: 20)
.background(Circle().fill(Theme.amber))
Text(text)
.font(.system(size: 12.5, weight: .medium, design: .rounded))
.foregroundStyle(Theme.text.opacity(0.92))
.fixedSize(horizontal: false, vertical: true)
}
}
private var aboutSection: some View {
VStack(alignment: .leading, spacing: 8) {
Label("关于", systemImage: "info.circle")
.font(.system(size: 13, weight: .bold, design: .rounded))
.foregroundStyle(Theme.amber)
infoRow("应用", "觅声 for iOS 1.2.0（原生 SwiftUI + 内置音源）")
infoRow("包标识", "top.izuna.misheng")
infoRow("播放界面", "Folia Stage 播放舞台（高保真还原 Folia 巨幅歌词、动态几何背景与底部胶囊控制条）")
infoRow("后端能力", "独立模式内置咪咕 / 网易云 / 酷我 / QQ 直连；电脑模式兼容觅声后端 /api v2")
Text("当前版本支持搜索、播放、Folia 风格播放舞台、歌词、封面、音质切换与公开歌单导入；不含下载管理、QQ 日推和本地曲库融合（这些功能依赖 Folia 桌面模组的数据与登录态）。")
.font(.system(size: 11.5, weight: .medium, design: .rounded))
.foregroundStyle(Theme.subtext.opacity(0.8))
.padding(.top, 2)
.fixedSize(horizontal: false, vertical: true)
}
.padding(16)
.glassCard(cornerRadius: 22)
}
private func infoRow(_ key: String, _ value: String) -> some View {
HStack(alignment: .top, spacing: 8) {
Text(key)
.font(.system(size: 12, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.subtext)
.frame(width: 58, alignment: .leading)
Text(value)
.font(.system(size: 12, weight: .medium, design: .rounded))
.foregroundStyle(Theme.text.opacity(0.9))
.fixedSize(horizontal: false, vertical: true)
}
}
}
