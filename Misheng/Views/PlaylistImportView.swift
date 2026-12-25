import SwiftUI
import UIKit

struct PlaylistImportView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var library: PlaylistLibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var link: String = ""

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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

                    VStack(alignment: .leading, spacing: 12) {
                        Label("粘贴歌单链接 / 歌单包直链", systemImage: "link")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.amber)
                        Text(store.isStandalone
                            ? "支持网易云 / QQ 音乐公开歌单链接；也支持电脑导出的 JSON 歌单包直链（含日推、日推汇总），导入后会保存在手机本地，可随时一键刷新同步。可读版 .md 清单不能导入。"
                            : "支持 网易云音乐 / QQ音乐 / 酷我音乐 / 咪咕音乐 的公开歌单链接。导入后歌单会出现在首页列表，点歌曲自动匹配可用音源并播放。")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.subtext)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("", text: $link, prompt: Text("粘贴 JSON 直链或音乐歌单链接").foregroundStyle(Theme.subtext.opacity(0.6)))
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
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
                            Spacer()
                            Button {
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
                                .background(Capsule().fill(Theme.accent.opacity(canSubmit ? 1 : 0.45)))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmit)
                        }
                        if let err = library.errorMessage, !err.isEmpty {
                            Text(err)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.red.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16)
                    .glassCard(cornerRadius: 22)

                    if !library.packageURL.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("上次同步的歌单包", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.amber)
                            Text(library.packageURL)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.subtext)
                                .lineLimit(2)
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
                        .padding(16)
                        .glassCard(cornerRadius: 22)
                    }

                    if !library.playlists.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("手机里的歌单（\(library.playlists.count)）", systemImage: "music.note.list")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.amber)
                            ForEach(library.playlists) { playlist in
                                Button {
                                    library.open(id: playlist.id, in: store)
                                    dismiss()
                                } label: {
                                    HStack {
                                        Image(systemName: library.activePlaylistID == playlist.id ? "checkmark.circle.fill" : "music.note")
                                            .foregroundStyle(library.activePlaylistID == playlist.id ? Theme.accent : Theme.subtext)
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
                        }
                        .padding(16)
                        .glassCard(cornerRadius: 22)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onAppear {
            library.errorMessage = nil
        }
    }

    private var busy: Bool {
        library.isSyncing || store.isImportingPlaylist
    }

    private var canSubmit: Bool {
        !busy && !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
