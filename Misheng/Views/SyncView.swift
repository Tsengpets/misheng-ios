import SwiftUI

struct SyncView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var library: PlaylistLibraryStore
    @ObservedObject private var sync = SyncStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var draftURL: String = ""
    @State private var draftToken: String = ""

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    configCard
                    statusCard
                    actionCard
                    infoCard
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onAppear {
            draftURL = sync.config.baseURL
            draftToken = sync.config.token
        }
    }

    // MARK: - 顶部标题

    private var headerRow: some View {
        HStack {
            Text("云同步")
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
    }

    // MARK: - 配置卡片

    private var configCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("同步服务配置", systemImage: "cloud")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            Text("填写部署在 Cloudflare Worker（或任意兼容协议的 HTTP 服务）上的同步地址与 Token。配置只保存在本机，不会写入仓库。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            urlField
            tokenField
            deviceRow

            Toggle(isOn: Binding(
                get: { sync.config.enabled },
                set: { sync.config.enabled = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启用云同步")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("开启后可手动点击「立即同步」，本地歌单会与云端合并")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                }
            }
            .tint(Theme.amber)

            saveButton
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var urlField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("服务器地址")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.subtext)
            TextField("", text: $draftURL, prompt: Text("https://sync.example.workers.dev").foregroundStyle(Theme.subtext.opacity(0.6)))
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        }
    }

    private var tokenField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("同步 Token")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.subtext)
            SecureField("", text: $draftToken, prompt: Text("Bearer Token").foregroundStyle(Theme.subtext.opacity(0.6)))
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        }
    }

    private var deviceRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("本机设备 ID")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .frame(width: 78, alignment: .leading)
            Text(sync.config.deviceId)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }

    private var saveButton: some View {
        Button {
            commitConfig()
        } label: {
            Text("保存配置")
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(configDirty == false)
    }

    // MARK: - 状态卡片

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("同步状态", systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            statusRow(key: "上次同步", value: lastSyncText)
            statusRow(key: "服务端版本", value: "revision \(sync.serverRevision)")
            statusRow(key: "本地待同步删除", value: "\(sync.tombstones.count) 条")

            if let message = sync.lastMessage, !message.isEmpty {
                Text(message)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.green.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = sync.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func statusRow(key: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(key)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .frame(width: 104, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.9))
            Spacer()
        }
    }

    // MARK: - 操作卡片

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("手动操作", systemImage: "gearshape")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            testButton
            syncButton
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var testButton: some View {
        Button {
            Task {
                _ = await sync.testConnection()
            }
        } label: {
            HStack(spacing: 6) {
                if sync.isSyncing {
                    ProgressView().controlSize(.mini).tint(Theme.text)
                } else {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                }
                Text("测试连接")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(sync.isSyncing || !urlReady)
    }

    private var syncButton: some View {
        Button {
            commitConfig()
            Task {
                do {
                    let merged = try await sync.sync(localPlaylists: library.playlists)
                    library.replaceAll(with: merged)
                } catch {
                    // sync.lastError 已由 SyncStore 写入；此处不再覆盖本地状态
                }
            }
        } label: {
            HStack(spacing: 6) {
                if sync.isSyncing {
                    ProgressView().controlSize(.mini).tint(Theme.ink)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
                Text(sync.isSyncing ? "正在同步…" : "立即同步")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Capsule().fill(Theme.accent).opacity(configReady && sync.config.enabled ? 1 : 0.45))
        }
        .buttonStyle(.plain)
        .disabled(sync.isSyncing || !configReady)
    }

    // MARK: - 说明卡片

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("说明", systemImage: "info.circle")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            infoText("协议：GET /v1/playlists 拉取全量快照，PUT /v1/playlists 合并上传；鉴权使用 Authorization: Bearer <Token>。")
            infoText("建议使用 HTTPS（Cloudflare Worker 自带 HTTPS），避免 Token 与歌单内容在传输中被窃听。")
            infoText("合并规则：同一歌单按最后修改时间（LWW）胜者保留；本地删除会记录墓碑并同步到云端，删除后又重建的歌单会保留新版本。")
            infoText("离线时可正常使用本地歌单；联网后点「立即同步」，本地与云端会按同一规则合并，不会覆盖掉远端独有歌单。")
            infoText("同步服务端部署与字段细节见 sync-worker/PROTOCOL.md。")
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func infoText(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(Theme.amber.opacity(0.7)).frame(width: 5, height: 5).padding(.top, 6)
            Text(text)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 派生状态

    private var lastSyncText: String {
        guard let date = sync.lastSyncAt else { return "尚未同步" }
        return Self.dateFormatter.string(from: date)
    }

    private var configDirty: Bool {
        draftURL.trimmingCharacters(in: .whitespacesAndNewlines) != sync.config.baseURL
            || draftToken.trimmingCharacters(in: .whitespacesAndNewlines) != sync.config.token
    }

    private var urlReady: Bool {
        !draftURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var configReady: Bool {
        urlReady && !draftToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func commitConfig() {
        sync.config.baseURL = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
        sync.config.token = draftToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
