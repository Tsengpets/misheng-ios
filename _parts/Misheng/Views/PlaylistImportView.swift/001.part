import SwiftUI
import UIKit

struct PlaylistImportView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var library: PlaylistLibraryStore
    @EnvironmentObject var downloads: DownloadStore
    @Environment(\.dismiss) private var dismiss
    @State private var link: String = ""
    @State private var showTools = false

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    importCard
                    if !library.packageURL.isEmpty {
                        syncCard
                    }
                    if !library.playlists.isEmpty {
                        playlistsCard
                    }
                    manageCard
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .sheet(isPresented: $showTools) {
            PlaylistToolsView()
                .environmentObject(store)
                .environmentObject(library)
                .environmentObject(downloads)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onAppear {
            library.errorMessage = nil
        }
    }

    private var headerRow: some View {
        HStack {
            Text("歌单与同步")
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

    private var importHint: String {
        if store.isStandalone {
            return "支持网易云 / QQ 音乐公开歌单链接（导入后写入本机歌单库并持久化）；也支持电脑导出的 JSON 歌单包直链（含日推、日推汇总），导入后会保存在手机本地，可随时一键刷新同步。可读版 .md 清单不能导入。"
        }
        return "支持 网易云音乐 / QQ音乐 / 酷我音乐 / 咪咕音乐 的公开歌单链接。导入后歌单会出现在首页列表，点歌曲自动匹配可用音源并播放。"
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("粘贴歌单链接 / 歌单包直链", systemImage: "link")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text(importHint)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            linkField
            actionRow
            if let err = library.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var linkField: some View {
        let fieldBackground = RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
        let fieldBorder = RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1)
        return TextField("", text: $link, prompt: Text("粘贴 JSON 直链或音乐歌单链接").foregroundStyle(Theme.subtext.opacity(0.6)))
            .font(.system(size: 14, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.text)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(fieldBackground)
            .overlay(fieldBorder)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            pasteButton
            Spacer()
            submitButton
        }
    }

    private var pasteButton: some View {
        Button {
            if let text = UIPasteboard.general.string, !text.isEmpty {
                link = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } label: {
            Label("粘贴", systemImage: "doc.on.clipboard")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }

    private var submitButton: some View {
        return Button {
            let raw = link
            Task {
                let ok = await library.importFromLink(url: raw, player: store)
                if ok { dismiss() }
            }
        } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Theme.ink)
                }
                Text(busy ? "正在导入…" : "导入 / 同步")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Capsule().fill(Theme.accent).opacity(canSubmit ? 1 : 0.45))
        }
        .buttonStyle(.plain)
        .disabled(!canSubmit)
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("上次同步的歌单包", systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text(library.packageURL)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.subtext)
                .lineLimit(2)
            refreshButton
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var refreshButton: some View {
        Button {
            Task {
                let ok = await library.refresh(player: store)
                if ok { dismiss() }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                Text("刷新歌单包（同步电脑最新改动）")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private var playlistsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("手机里的歌单（\(library.playlists.count)）", systemImage: "music.note.list")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            ForEach(library.playlists) { playlist in
                playlistRow(playlist)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func playlistRow(_ playlist: LocalPlaylist) -> some View {
        let active = library.activePlaylistID == playlist.id
        return Button {
            library.open(id: playlist.id, in: store)
            dismiss()
        } label: {
            HStack {
                Image(systemName: active ? "checkmark.circle.fill" : "music.note")
                    .foregroundStyle(active ? Theme.amber : Theme.subtext)
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text("\(playlist.tracks.count) 首")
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

    private var manageCard: some View {
        Button {
            showTools = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                Text("歌单管理：新建 / 重命名 / 排序 / 体检修复 / 整单下载")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.subtext.opacity(0.6))
            }
            .padding(16)
            .glassCard(cornerRadius: 22)
        }
        .buttonStyle(.plain)
    }

    private var busy: Bool {
        library.isSyncing || store.isImportingPlaylist
    }

    private var canSubmit: Bool {
        !busy && !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}