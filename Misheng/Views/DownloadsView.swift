import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var downloads: DownloadStore
    @Environment(\.dismiss) private var dismiss
    @State private var showClearConfirm = false

    private static let bytesFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useGB, .useMB, .useKB, .useBytes]
        return formatter
    }()

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    storageCard
                    currentListCard
                    if !downloads.pendingOrder.isEmpty {
                        queueCard
                    }
                    if !downloads.items.isEmpty {
                        downloadedCard
                    }
                    if downloads.items.isEmpty && downloads.pendingOrder.isEmpty {
                        emptyState
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack {
            Text("下载与离线")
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

    // MARK: - Storage card

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("本地存储", systemImage: "internaldrive")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.amber)
                Spacer()
                Text("\(downloads.items.count) 首")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.subtext)
            }
            Text(Self.bytesFormatter.string(fromByteCount: downloads.totalBytes))
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
            Text("已下载歌曲离线可播，飞行模式也能听")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            clearButton
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
        .confirmationDialog("清理全部已下载歌曲？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清理全部", role: .destructive) {
                downloads.deleteAll()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除所有已下载的离线歌曲，此操作不可恢复。")
        }
    }

    private var clearButton: some View {
        Button {
            showClearConfirm = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                Text("清理全部")
            }
            .font(.system(size: 13.5, weight: .bold, design: .rounded))
            .foregroundStyle(Color.red.opacity(0.95))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color.red.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .disabled(downloads.items.isEmpty)
    }

    // MARK: - Current list card

    private var currentListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("当前列表", systemImage: "music.note.list")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text("共 \(store.tracks.count) 首歌曲")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
            if !store.isStandalone {
                Text("电脑后端模式暂不支持离线下载，请切到独立运行")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            downloadAllButton
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var canDownloadAll: Bool {
        store.isStandalone && !store.tracks.isEmpty
    }

    private var downloadAllButton: some View {
        Button {
            downloads.downloadAll(tracks: store.tracks, quality: store.preferredQuality)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle")
                Text("下载当前列表全部")
            }
            .font(.system(size: 13.5, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(Capsule().fill(Theme.accent).opacity(canDownloadAll ? 1 : 0.45))
        }
        .buttonStyle(.plain)
        .disabled(!canDownloadAll)
    }

    // MARK: - Queue card

    private var queueCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("下载队列", systemImage: "arrow.down.to.line")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            ForEach(downloads.pendingOrder, id: \.self) { key in
                if let state = downloads.states[key], !isCompleted(state) {
                    queueRow(key: key, state: state)
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func isCompleted(_ state: DownloadState) -> Bool {
        if case .completed = state { return true }
        return false
    }

    private func queueRow(key: String, state: DownloadState) -> some View {
        let item = itemMap[key]
        let track = pendingTrackMap[key]
        let title = item?.title ?? track?.songName ?? "下载任务"
        let artists = item?.artists ?? track?.singers ?? ""
        return HStack(spacing: 12) {
            CoverImage(url: queueCoverURL(item: item, track: track), size: 48, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if !artists.isEmpty {
                    Text(artists)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                        .lineLimit(1)
                }
                stateLine(state: state)
            }
            Spacer(minLength: 6)
            queueActions(key: key, state: state)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func stateLine(state: DownloadState) -> some View {
        switch state {
        case .queued:
            Text("排队等待中")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress)
                    .tint(Theme.amber)
                    .frame(maxWidth: 120)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
            }
        case .paused:
            Text("已暂停")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
        case .completed:
            Text("已完成")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.amber)
        case .failed(let message):
            Text(message)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.red.opacity(0.9))
                .lineLimit(2)
        }
    }

    private func queueActions(key: String, state: DownloadState) -> some View {
        HStack(spacing: 8) {
            switch state {
            case .downloading:
                Button {
                    downloads.pause(id: key)
                } label: {
                    actionIcon("pause.fill", tint: Theme.amber)
                }
                .buttonStyle(.plain)
            case .paused:
                Button {
                    downloads.resume(id: key, quality: store.preferredQuality)
                } label: {
                    actionIcon("play.fill", tint: Theme.amber)
                }
                .buttonStyle(.plain)
            case .failed:
                Button {
                    downloads.resume(id: key, quality: store.preferredQuality)
                } label: {
                    actionIcon("arrow.clockwise", tint: Theme.coral)
                }
                .buttonStyle(.plain)
            case .queued, .completed:
                EmptyView()
            }
            Button {
                downloads.delete(id: key)
            } label: {
                actionIcon("trash", tint: Color.red.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
    }

    private func actionIcon(_ name: String, tint: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Color.white.opacity(0.07)))
    }

    // MARK: - Downloaded card

    private var downloadedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("已下载（\(downloads.items.count)）", systemImage: "arrow.down.circle.fill")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            ForEach(downloads.items) { item in
                downloadedRow(item)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func downloadedRow(_ item: DownloadItem) -> some View {
        HStack(spacing: 12) {
            CoverImage(url: URL(string: item.coverURL), size: 52, cornerRadius: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(item.artists)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Pill(text: item.sourceLabel.isEmpty ? item.sourceShort : item.sourceLabel, tint: Theme.amber)
                    if !item.qualityLabel.isEmpty {
                        Pill(text: item.qualityLabel, tint: item.lossless ? Theme.peach : Theme.coral)
                    }
                    Text(Self.bytesFormatter.string(fromByteCount: item.bytes))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext.opacity(0.75))
                    Text(formatTime(Double(item.durationMs) / 1000.0))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.subtext.opacity(0.75))
                }
            }
            Spacer(minLength: 6)
            Button {
                downloads.delete(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.red.opacity(0.85))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            store.play(downloads.itemTrack(item))
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Theme.subtext.opacity(0.6))
            Text("还没有离线歌曲")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
            Text("在当前列表选择「下载当前列表全部」，或在歌曲列表中下载想听的曲目；下载后飞行模式也能播放。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }

    // MARK: - Helpers

    private var itemMap: [String: DownloadItem] {
        var map: [String: DownloadItem] = [:]
        for item in downloads.items {
            map[item.id] = item
        }
        return map
    }

    private var pendingTrackMap: [String: Track] {
        var map: [String: Track] = [:]
        for track in store.tracks {
            map[DownloadStore.key(for: track)] = track
        }
        return map
    }

    private func queueCoverURL(item: DownloadItem?, track: Track?) -> URL? {
        let raw = item?.coverURL ?? track?.coverURL ?? ""
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
}
