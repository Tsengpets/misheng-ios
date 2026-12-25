import SwiftUI
import UIKit

struct PlaylistImportView: View {
    @EnvironmentObject var store: PlayerStore
    @Environment(\.dismiss) private var dismiss
    @State private var link: String = ""

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("导入歌单")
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
                        Label("粘贴歌单链接", systemImage: "link")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.amber)
                        Text("支持 网易云音乐 / QQ音乐 / 酷我音乐 / 咪咕音乐 的公开歌单链接。导入后歌单会出现在首页列表，点歌曲自动匹配可用音源并播放。")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.subtext)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("", text: $link, axis: .vertical, prompt: Text("https://music.163.com/playlist?id=…").foregroundStyle(Theme.subtext.opacity(0.6)))
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .lineLimit(2...4)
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
                                    let ok = await store.importPlaylist(url: raw)
                                    if ok { dismiss() }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if store.isImportingPlaylist {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .tint(Theme.ink)
                                    }
                                    Text(store.isImportingPlaylist ? "正在导入…" : "导入歌单")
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
                        if let err = store.playlistImportError, !err.isEmpty {
                            Text(err)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.red.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16)
                    .glassCard(cornerRadius: 22)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onAppear {
            store.playlistImportError = nil
        }
    }

    private var canSubmit: Bool {
        !store.isImportingPlaylist && !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
