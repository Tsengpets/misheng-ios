import SwiftUI
import UIKit

struct QQDailyView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var library: PlaylistLibraryStore
    @EnvironmentObject var daily: QQDailyService
    @Environment(\.dismiss) private var dismiss
    @State private var cookieText: String = ""

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    loginCard
                    cookieCard
                    syncCard
                    archiveCard
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
    }

    // MARK: - 标题栏

    private var headerRow: some View {
        HStack {
            Text("QQ 日推")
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

    // MARK: - 登录卡片

    private var loginStateText: String {
        switch daily.loginState {
        case .idle:
            return "尚未登录，扫码或粘贴 Cookie 后同步今日日推"
        case .waitingScan:
            return "请用手机 QQ 扫码"
        case .scanned:
            return "已扫码，请在手机上确认"
        case .confirmed:
            return "登录成功"
        case .expired:
            return "二维码已过期，点击刷新"
        case .failed(let message):
            return message
        }
    }

    private var loginStateColor: Color {
        if case .failed = daily.loginState {
            return Color.red.opacity(0.9)
        }
        return Theme.subtext
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("QQ 登录", systemImage: "person.crop.circle")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            if daily.isLoggedIn {
                loggedInRow
            } else {
                loginHint
                qrImageView
                stateText
                loginButtons
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var loggedInRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("已登录")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(daily.nickname.isEmpty ? "QQ 音乐" : daily.nickname)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
            }
            Spacer()
            logoutButton
        }
    }

    private var loginHint: some View {
        Text("扫码登录 QQ 音乐后可同步今日私人推荐；若扫码被风控拦截，可在下方粘贴 Cookie 兜底。")
            .font(.system(size: 12.5, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.subtext)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var qrImageView: some View {
        if let data = daily.qrImageData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .frame(width: 160, height: 160)
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var stateText: some View {
        Text(loginStateText)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(loginStateColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var loginButtons: some View {
        HStack(spacing: 10) {
            Button {
                daily.startQRLogin()
            } label: {
                Label("获取登录二维码", systemImage: "qrcode")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)

            if daily.qrImageData != nil {
                Button {
                    Task {
                        await daily.refreshQRImage()
                    }
                } label: {
                    Label("刷新二维码", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var logoutButton: some View {
        Button {
            daily.logout()
        } label: {
            Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 手动 Cookie 兜底卡片

    private var cookieCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Cookie 兜底", systemImage: "cookie")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            Text("扫码不可用时，可从浏览器已登录的 QQ 音乐页面复制 Cookie 粘贴到这里保存。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            cookieField

            HStack(spacing: 10) {
                Button {
                    Task {
                        await daily.setManualCookie(cookieText)
                    }
                } label: {
                    Label("保存 Cookie", systemImage: "square.and.arrow.down")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(cookieText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if daily.hasManualCookie {
                    Text("已保存手动 Cookie")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.amber)
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var cookieField: some View {
        let fieldBackground = RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
        let fieldBorder = RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1)
        return SecureField("", text: $cookieText, prompt: Text("粘贴 QQ 音乐 Cookie").foregroundStyle(Theme.subtext.opacity(0.6)))
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(fieldBackground)
            .overlay(fieldBorder)
    }

    // MARK: - 同步卡片

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("今日日推", systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            if let date = daily.lastSyncedDate, !date.isEmpty {
                Text("上次同步：\(date)")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
            }

            syncButton

            if let error = daily.lastError, !error.isEmpty {
                errorBar(error)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var syncButton: some View {
        Button {
            Task {
                await daily.syncToday()
            }
        } label: {
            HStack(spacing: 6) {
                if daily.isSyncing {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Theme.ink)
                }
                Text(daily.isSyncing ? "正在同步…" : "同步今日日推")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Capsule().fill(Theme.accent).opacity(daily.isSyncing ? 0.45 : 1))
        }
        .buttonStyle(.plain)
        .disabled(daily.isSyncing)
    }

    private func errorBar(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.red.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task {
                    await daily.syncToday()
                }
            } label: {
                Label("重试", systemImage: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .disabled(daily.isSyncing)
        }
    }

    // MARK: - 归档列表

    private var archiveCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("历史日推（\(daily.archives.count)）", systemImage: "music.note.list")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)

            aggregateButton

            if daily.archives.isEmpty {
                Text("暂无历史日推记录，登录并同步今日日推后会按日期归档在这里。")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(daily.archives) { archive in
                    archiveRow(archive)
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var aggregateButton: some View {
        Button {
            openAggregate()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                Text("打开日推汇总")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(daily.archives.isEmpty)
    }

    private func archiveRow(_ archive: QQDailyArchive) -> some View {
        Button {
            openArchive(archive)
        } label: {
            HStack {
                Image(systemName: "music.note")
                    .foregroundStyle(Theme.subtext)
                VStack(alignment: .leading, spacing: 2) {
                    Text(archive.title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text("\(archive.tracks.count) 首")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.subtext.opacity(0.6))
            }
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 跳转逻辑

    private func localTracks(for archive: QQDailyArchive) -> [LocalPlaylistTrack] {
        archive.tracks.enumerated().map { index, song in
            LocalPlaylistTrack(
                title: song.title,
                artists: song.artists,
                album: song.album,
                durationMs: song.durationMs,
                coverURL: song.coverURL,
                provider: "folium.musicdl.qq",
                localId: "qq",
                qqMid: song.qqMid,
                key: "daily:\(archive.date):\(song.qqMid.isEmpty ? "\(index)" : song.qqMid)"
            )
        }
    }

    private func openArchive(_ archive: QQDailyArchive) {
        let tracks = localTracks(for: archive)
        library.ensureDailyArchive(date: archive.date, tracks: tracks)
        library.open(id: "daily-\(archive.date)", in: store)
        dismiss()
    }

    private func openAggregate() {
        guard let playlist = library.rebuildDailyAggregate() else { return }
        library.open(id: playlist.id, in: store)
        dismiss()
    }
}
