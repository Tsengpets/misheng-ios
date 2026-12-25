import SwiftUI
import UniformTypeIdentifiers

struct LocalFilesView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var localFiles: LocalFileLibrary
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var statusMessage: String? = nil

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    summaryCard
                    listCard
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task {
                    let count = await localFiles.importFiles(urls: urls)
                    statusMessage = count > 0 ? "已导入 \(count) 首本地音频" : "没有可导入的音频文件"
                }
            case .failure(let error):
                statusMessage = "导入失败：\(error.localizedDescription)"
            }
        }
    }

    private var headerRow: some View {
        HStack {
            Text("本地文件")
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

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(localStorageText)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("\(localFiles.items.count) 首 · 导入后保存在手机本地，飞行模式也能听")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                }
                Spacer()
            }
            actionRow
            if let message = statusMessage, !message.isEmpty {
                Text(message)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            importButton
            Spacer()
            openPlaylistButton
        }
    }

    private var importButton: some View {
        Button {
            showImporter = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder.badge.plus")
                Text("从文件 App 导入音频")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(Theme.accent))
        }
        .buttonStyle(.plain)
    }

    private var openPlaylistButton: some View {
        Button {
            store.openLocalFiles()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "text.badge.plus")
                Text("在播放列表打开")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(localFiles.items.isEmpty)
    }

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("已导入音频（\(localFiles.items.count)）", systemImage: "music.note.list")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            if localFiles.items.isEmpty {
                emptyState
            } else {
                ForEach(localFiles.items) { item in
                    fileRow(item)
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.subtext.opacity(0.6))
            Text("还没有本地音频")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
            Text("点击上方「从文件 App 导入音频」，选择音乐文件即可。")
                .font(.system(size: 12.5, weight: .medium, design: . rounded))
                .foregroundStyle(Theme.subtext)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func fileRow(_ item: LocalAudioItem) -> some View {
        let track = localFiles.track(for: item)
        return HStack(spacing: 12) {
            CoverImage(url: nil, size: 52, cornerRadius: 13)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.artists)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                        .lineLimit(1)
                    Text(track.duration)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                    Text(track.fileSize)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                }
            }
            Spacer()
            Button {
                store.play(track)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)
            Button {
                localFiles.delete(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.subtext)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }

    private var localStorageText: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return "占用 \(formatter.string(fromByteCount: localFiles.totalBytes))"
    }
}
