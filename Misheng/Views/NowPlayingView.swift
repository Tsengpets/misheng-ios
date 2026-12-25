import SwiftUI

struct QualityOption: Identifiable {
    let id: String
    let title: String
}

struct NowPlayingView: View {
    @EnvironmentObject var store: PlayerStore
    @Environment(\.dismiss) private var dismiss
    @State private var scrubValue: Double?

    private let qualityOptions: [QualityOption] = [
        QualityOption(id: "standard", title: "标准"),
        QualityOption(id: "high", title: "高品"),
        QualityOption(id: "lossless", title: "无损")
    ]

    var body: some View {
        ZStack {
            Theme.background
            VStack(spacing: 0) {
                topBar
                if let track = store.currentTrack {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            coverSection(track: track)
                            titleSection(track: track)
                            progressSection
                            transport
                            qualityRow
                            lyricsSection
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 30)
                    }
                } else {
                    Spacer()
                    Text("还没有正在播放的歌曲")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                    Spacer()
                }
            }
            if let toast = store.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassCard(cornerRadius: 18)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 58)
                    .padding(.horizontal, 24)
                    .transition(.opacity)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .animation(.easeInOut(duration: 0.2), value: store.toast)
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .frame(width: 38, height: 38)
                    .glassCard(cornerRadius: 19)
            }
            .buttonStyle(.plain)
            Spacer()
            VStack(spacing: 2) {
                Text("正在播放")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("觅声 · \(store.currentTrack?.sourceLabel ?? "")")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.subtext.opacity(0.8))
            }
            Spacer()
            Color.clear.frame(width: 38, height: 38)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    // MARK: - Cover / title

    private func coverSection(track: Track) -> some View {
        let artURL: URL? = {
            guard !track.coverURL.isEmpty, let base = store.baseURL else { return nil }
            return base.appendingPathComponent("api/cover/\(track.token)")
        }()
        return ZStack {
            RoundedRectangle(cornerRadius: 40, style: .continuous)
                .fill(Theme.accent.opacity(0.4))
                .frame(width: 300, height: 300)
                .blur(radius: 46)
            CoverImage(url: artURL, size: 276, cornerRadius: 32)
                .shadow(color: Color.black.opacity(0.45), radius: 24, y: 14)
        }
        .padding(.top, 8)
    }

    private func titleSection(track: Track) -> some View {
        VStack(spacing: 6) {
            Text(track.songName)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(track.singers)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineLimit(1)
            HStack(spacing: 6) {
                Pill(text: track.source.isEmpty ? "音源" : track.source, tint: Theme.amber)
                if !store.currentQualityLabel.isEmpty {
                    Pill(text: store.currentQualityLabel, tint: Theme.coral)
                }
                if !track.ext.isEmpty {
                    Pill(text: track.ext.uppercased(), tint: Theme.peach)
                }
            }
            .padding(.top, 2)
        }
    }

    // MARK: - Progress

    private var progressSection: some View {
        let total = max(store.duration, 0.001)
        let shown = scrubValue ?? store.currentTime
        return VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { min(max(scrubValue ?? store.currentTime, 0), total) },
                    set: { scrubValue = $0 }
                ),
                in: 0...total,
                onEditingChanged: { editing in
                    if !editing, let value = scrubValue {
                        store.seek(to: value)
                        scrubValue = nil
                    }
                }
            )
            .tint(Theme.amber)
            HStack {
                Text(formatTime(shown))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
                Spacer()
                Text(formatTime(store.duration))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
            }
        }
    }

    // MARK: - Transport

    private var transport: some View {
        HStack(spacing: 30) {
            Button {
                store.previous()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .frame(width: 54, height: 54)
            }
            .buttonStyle(.plain)

            Button {
                store.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 78, height: 78)
                        .shadow(color: Theme.coral.opacity(0.45), radius: 16, y: 8)
                    if store.isBuffering {
                        ProgressView()
                            .tint(Theme.ink)
                            .scaleEffect(1.2)
                    } else {
                        Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                            .offset(x: store.isPlaying ? 0 : 3)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                store.next()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .frame(width: 54, height: 54)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }

    // MARK: - Quality

    private var qualityRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "dial.medium.fill")
                .foregroundStyle(Theme.amber)
            Text("音质")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.subtext)
            Spacer()
            ForEach(qualityOptions) { item in
                Button {
                    store.changeQuality(item.id)
                } label: {
                    Text(item.title)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 18)
    }

    // MARK: - Lyrics

    private var lyricsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("歌词", systemImage: "text.quote")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer()
                if store.lyricsLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Theme.amber)
                }
            }
            if store.lyrics.isEmpty && !store.lyricsLoading {
                Text("暂无歌词")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(store.lyrics) { line in
                                Text(line.text)
                                    .font(.system(size: store.currentLyricIndex == line.id ? 16 : 14,
                                                  weight: store.currentLyricIndex == line.id ? .bold : .medium,
                                                  design: .rounded))
                                    .foregroundStyle(store.currentLyricIndex == line.id ? Theme.peach : Theme.subtext.opacity(0.72))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        store.seek(to: line.time)
                                    }
                                    .id(line.id)
                            }
                        }
                        .padding(.vertical, 14)
                        .padding(.horizontal, 10)
                    }
                    .frame(height: 220)
                    .onChange(of: store.currentLyricIndex) { _, newValue in
                        guard newValue >= 0 else { return }
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 22)
    }
}
