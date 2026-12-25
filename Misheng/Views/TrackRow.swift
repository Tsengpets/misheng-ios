import SwiftUI

struct TrackRow: View {
    @EnvironmentObject var store: PlayerStore
    let track: Track
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                CoverImage(url: coverURL, size: 56, cornerRadius: 15)
                if isCurrent {
                    Image(systemName: isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .padding(5)
                        .background(Circle().fill(Theme.accent))
                        .offset(x: 5, y: 5)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(track.songName)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(isCurrent ? Theme.peach : Theme.text)
                    .lineLimit(1)
                Text(track.singers)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Pill(text: track.source.isEmpty ? "音源" : track.source, tint: Theme.amber)
                    if !track.qualityLabel.isEmpty {
                        Pill(text: track.qualityLabel, tint: track.lossless ? Theme.peach : Theme.coral)
                    }
                    if !track.ext.isEmpty {
                        Text(track.ext.uppercased())
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.subtext.opacity(0.75))
                    }
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 5) {
                Text(track.duration.isEmpty ? "--:--" : track.duration)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
                if !track.fileSize.isEmpty {
                    Text(track.fileSize)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext.opacity(0.65))
                }
                if store.resolvingTrackToken == track.token {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Theme.amber)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: isCurrent ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(isCurrent ? Theme.coral : Theme.amber.opacity(0.9))
                }
            }
        }
        .padding(10)
        .glassCard(cornerRadius: 20)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isCurrent ? Theme.amber.opacity(0.55) : Color.clear, lineWidth: 1.2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var coverURL: URL? {
        guard !track.coverURL.isEmpty else { return nil }
        if track.isPlaylistPlaceholder {
            return URL(string: track.coverURL)
        }
        guard let base = store.baseURL else { return nil }
        return base.appendingPathComponent("api/cover/\(track.token)")
    }
}
