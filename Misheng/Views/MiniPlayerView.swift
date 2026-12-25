import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject var store: PlayerStore

    var body: some View {
        if let track = store.currentTrack {
            HStack(spacing: 10) {
                Button {
                    store.showNowPlaying = true
                } label: {
                    HStack(spacing: 11) {
                        CoverImage(url: coverURL(track), size: 44, cornerRadius: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.songName)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Text(store.isBuffering ? "缓冲中…" : track.singers)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.subtext)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    store.togglePlayPause()
                } label: {
                    Group {
                        if store.isBuffering {
                            ProgressView().tint(Theme.peach)
                        } else {
                            Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Theme.peach)
                        }
                    }
                    .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)

                Button {
                    store.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .frame(width: 34, height: 40)
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .padding(.vertical, 7)
            .glassCard(cornerRadius: 26)
            .overlay(alignment: .bottom) { progressLine }
        }
    }

    private var progressLine: some View {
        GeometryReader { geo in
            let ratio = store.duration > 0 ? min(1, max(0, store.currentTime / store.duration)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule().fill(Theme.accent).frame(width: geo.size.width * ratio)
            }
        }
        .frame(height: 2.5)
        .padding(.horizontal, 20)
        .offset(y: 1.2)
        .allowsHitTesting(false)
    }

    private func coverURL(_ track: Track) -> URL? {
        guard !track.coverURL.isEmpty, let base = store.baseURL else { return nil }
        return base.appendingPathComponent("api/cover/\(track.token)")
    }
}
