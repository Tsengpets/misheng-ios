import SwiftUI

struct PlaylistToolsView: View {
    @EnvironmentObject var store: PlayerStore
    @EnvironmentObject var library: PlaylistLibraryStore
    @EnvironmentObject var downloads: DownloadStore
    @Environment(\.dismiss) private var dismiss

    @State private var newName: String = ""
    @State private var saveName: String = "我的歌单"
    @State private var expandedID: String?
    @State private var renameTarget: LocalPlaylist?
    @State private var renameText: String = ""
    @State private var deleteTarget: LocalPlaylist?
    @State private var reportByID: [String: PlaylistHealthReport] = [:]
    @State private var localMessage: String?

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    createCard
                    saveCurrentCard
                    if !library.playlists.isEmpty {
                        playlistsCard
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onAppear {
            library.errorMessage = nil
        }
        .alert("重命名歌单", isPresented: renameAlertBinding) {
            TextField("歌单名称", text: $renameText)
            Button("取消", role: .cancel) {
                renameTarget = nil
            }
            Button("保存") {
                commitRename()
            }
        }
        .confirmationDialog("删除歌单", isPresented: deleteDialogBinding, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                commitDelete()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不可恢复，歌单内曲目将不再出现在首页列表。")
        }
    }

    // MARK: - 标题栏

    private var headerRow: some View {
        HStack {
            Text("歌单管理")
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

    // MARK: - 新建歌单

    private var createCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("新建歌单", systemImage: "plus.circle")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            TextField("", text: $newName, prompt: Text("输入歌单名称").foregroundStyle(Theme.subtext.opacity(0.6)))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(fieldBackground)
                .overlay(fieldBorder)
            Button {
                createNewPlaylist()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("新建")
                }
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    // MARK: - 保存当前列表

    private var saveCurrentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("把当前列表保存为歌单", systemImage: "square.and.arrow.down.on.square")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            if store.tracks.isEmpty {
                Text("当前列表还没有曲目，先搜索并添加歌曲后再保存。")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("当前列表共 \(store.tracks.count) 首，保存后可随时打开、重命名或整单下载。")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("", text: $saveName, prompt: Text("我的歌单").foregroundStyle(Theme.subtext.opacity(0.6)))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(fieldBackground)
                    .overlay(fieldBorder)
                Button {
                    saveCurrentList()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down")
                        Text("保存当前列表")
                    }
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    // MARK: - 歌单列表

    private var playlistsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("我的歌单（\(library.playlists.count)）", systemImage: "music.note.list")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            if let err = library.errorMessage, !err.isEmpty {
                errorBar(err)
            } else if let msg = localMessage {
                infoBar(msg)
            }
            ForEach(library.playlists) { playlist in
                playlistRow(playlist)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func playlistRow(_ playlist: LocalPlaylist) -> some View {
        let active = library.activePlaylistID == playlist.id
        let expanded = expandedID == playlist.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.amber.opacity(0.35), Theme.coral.opacity(0.28)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "music.note")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.peach.opacity(0.9))
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text("\(playlist.tracks.count) 首")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.subtext)
                        if active {
                            Pill(text: "当前", tint: Theme.amber)
                        }
                    }
                }
                Spacer()
                Button {
                    expandedID = expanded ? nil : playlist.id
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.subtext)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }
            actionRow(for: playlist)
            if let report = reportByID[playlist.id] {
                reportView(report)
            }
            if expanded {
                trackList(playlist)
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }

    private func actionRow(for playlist: LocalPlaylist) -> some View {
        HStack(spacing: 8) {
            actionButton(title: "打开", systemImage: "play.fill", tint: Theme.amber) {
                library.open(id: playlist.id, in: store)
                dismiss()
            }
            actionButton(title: "重命名", systemImage: "pencil", tint: Theme.peach) {
                renameTarget = playlist
                renameText = playlist.name
            }
            actionButton(title: "删除", systemImage: "trash", tint: Theme.coral) {
                deleteTarget = playlist
            }
            Spacer(minLength: 0)
            actionButton(title: "体检", systemImage: "checkmark.shield", tint: Theme.amber) {
                runHealthCheck(playlist)
            }
            actionButton(title: "下载", systemImage: "arrow.down.circle", tint: Theme.peach) {
            downloadPlaylist(playlist)
            }
        }
    }

    private func actionButton(title: String, systemImage: String, tint: Color,
                              disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(disabled ? Theme.subtext.opacity(0.5) : tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - 体检修复报告

    private func reportView(_ report: PlaylistHealthReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("已修复 \(report.fixedCount) 项，剩余 \(report.remaining.count) 项")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.subtext)
            ForEach(Array(report.remaining.prefix(3).enumerated()), id: \.offset) { _, issue in
                HStack(alignment: .top, spacing: 6) {
                    Text("·")
                        .foregroundStyle(Theme.coral)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(issue.title)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text(issue.message)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.subtext)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    // MARK: - 展开曲目管理

    private func trackList(_ playlist: LocalPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if playlist.tracks.isEmpty {
                Text("歌单内暂无曲目。")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
            } else {
                ForEach(Array(playlist.tracks.enumerated()), id: \.offset) { index, track in
                    trackRow(playlist: playlist, track: track, index: index)
                }
            }
        }
    }

    private func trackRow(playlist: LocalPlaylist, track: LocalPlaylistTrack, index: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text("\(track.artists.isEmpty ? "未知艺人" : track.artists) · \(track.sourceShort)")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            HStack(spacing: 6) {
                trackControl(systemImage: "chevron.up", tint: Theme.subtext, disabled: index == 0) {
                    library.moveTrack(from: index, to: index - 1, inPlaylist: playlist.id)
                }
                trackControl(systemImage: "chevron.down", tint: Theme.subtext,
                             disabled: index == playlist.tracks.count - 1) {
                    library.moveTrack(from: index, to: index + 1, inPlaylist: playlist.id)
                }
                trackControl(systemImage: "arrow.up.to.line", tint: Theme.amber) {
                    library.moveTrackToTop(key: track.key, inPlaylist: playlist.id)
                }
                trackControl(systemImage: "trash", tint: Theme.coral) {
                    library.removeTrack(key: track.key, fromPlaylist: playlist.id)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    private func trackControl(systemImage: String, tint: Color, disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(disabled ? Theme.subtext.opacity(0.4) : tint)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - 动作

    private func createNewPlaylist() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            store.toastMessage("请输入歌单名称")
            return
        }
        _ = library.createPlaylist(name: name)
        store.toastMessage("已新建歌单「\(name)」")
        newName = ""
    }

    private func saveCurrentList() {
        let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "我的歌单" : name
        let playlist = library.createPlaylist(name: finalName)
        let tracks = store.tracks.compactMap { library.makeLocalTrack(from: $0, playlistID: playlist.id) }
        library.upsertPlaylist(id: playlist.id, name: finalName, tracks: tracks)
        store.toastMessage("已保存 \(tracks.count) 首到歌单「\(finalName)」")
        saveName = "我的歌单"
    }

    private func runHealthCheck(_ playlist: LocalPlaylist) {
        let report = library.healthCheck(playlistID: playlist.id, autoFix: true)
        reportByID[playlist.id] = report
        store.toastMessage("已修复 \(report.fixedCount) 项，剩余 \(report.remaining.count) 项")
    }

    private func downloadPlaylist(_ playlist: LocalPlaylist) {
        let tracks = playlist.tracks.enumerated().map { Track(localTrack: $0.element, index: $0.offset) }
        guard !tracks.isEmpty else {
            store.toastMessage("歌单内暂无曲目可下载")
            return
        }
        guard store.isStandalone else {
            store.toastMessage("电脑后端模式暂不支持离线下载，请切到独立运行")
            return
        }
        downloads.downloadAll(tracks: tracks, quality: store.preferredQuality)
        store.toastMessage("已加入下载队列：\(tracks.count) 首")
    }

    private func commitRename() {
        guard let target = renameTarget else { return }
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !newName.isEmpty {
            library.renamePlaylist(id: target.id, to: newName)
            store.toastMessage("歌单已重命名为「\(newName)」")
        }
        renameTarget = nil
    }

    private func commitDelete() {
        guard let target = deleteTarget else { return }
        library.deletePlaylist(id: target.id)
        if expandedID == target.id {
            expandedID = nil
        }
        reportByID[target.id] = nil
        store.toastMessage("已删除歌单「\(target.name)」")
        deleteTarget = nil
    }

    // MARK: - 复用样式

    private var fieldBackground: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
    }

    private var fieldBorder: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1)
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })
    }

    private func errorBar(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.red.opacity(0.9))
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.red.opacity(0.08)))
    }

    private func infoBar(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.subtext)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
    }
}
