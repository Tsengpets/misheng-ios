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
                        Text("连接与设置")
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

                    serverSection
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
        if bootId.isEmpty { return "已连接觅声后端" }
        if store.backendVersion.isEmpty { return "已连接 · 后端会话 \(bootId.prefix(8))" }
        return "已连接 · 后端 v\(store.backendVersion) · 会话 \(bootId.prefix(8))"
    }

    private var usageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("怎么用", systemImage: "list.number")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            step("1", "电脑上打开 Folia（会自动拉起觅声后端，并允许局域网访问）")
            step("2", "确认 iPhone 和电脑连接在同一个 Wi-Fi")
            step("3", "上方状态显示「已连接」后，回到首页搜索并点击歌曲播放")
            step("4", "支持锁屏控制、后台播放、歌词同步和音质切换")
            step("5", "电脑端重启或更新后端后，正在播放的歌曲会自动重新搜索并续播")
            Text("注意：后端运行在这台电脑上，电脑关机、休眠或离开同一 Wi-Fi 后将无法播放。")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext.opacity(0.8))
                .padding(.top, 2)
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
            infoRow("应用", "觅声 for iOS 1.1.0（原生 SwiftUI）")
            infoRow("包标识", "top.izuna.misheng")
            infoRow("后端接口", "觅声后端 /api v2（搜索、播放、歌词、封面、音质、自动续播）")
            Text("当前版本支持搜索播放与公开歌单导入；不含下载管理、QQ 日推和本地曲库融合（这些功能依赖 Folia 桌面模组的数据与登录态）。")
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
