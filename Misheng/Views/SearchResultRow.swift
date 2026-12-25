import SwiftUI

/// 搜索合并行：一行展示同名同艺人的一组曲目，主区点击播放 primary，
/// 下方胶囊标签可切换到同组其它音源版本。
struct SearchResultRow: View {
    @EnvironmentObject var store: PlayerStore
    let group: SearchGroup

    private var primary: Track { group.primary }

    private var currentToken: String? { store.currentTrack?.token }

    private var isCurrent: Bool {
        guard let token = currentToken else { return false }
        return group.variants.contains { $0.token == token }
    }

    var body: some View {
        HStack(spacing: 12) {
            coverView
            infoView
            Spacer(minLength: 6)
            trailingView
        }
        .padding(10)
        .glassCard(cornerRadius: 20)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isCurrent ? Theme.amber.opacity(0.55) : Color.clear, lineWidth: 1.2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            store.select(group.primary)
        }
    }

    private var coverView: some View {
        ZStack(alignment: .bottomTrailing) {
            CoverImage(url: store.coverURL(for: group.primary), size: 56, cornerRadius: 15)
            if isCurrent {
                Image(systemName: store.isPlaying ? "waveform" : "pause.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(5)
                    .background(Circle().fill(Theme.accent))
                    .offset(x: 5, y: 5)
            }
        }
    }

    private var infoView: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(primary.songName)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(isCurrent ? Theme.peach : Theme.text)
                .lineLimit(1)
            Text(primary.singers)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineLimit(1)
            if group.variants.count > 1 {
                variantRow
            }
        }
    }

    private var variantRow: some View {
        HStack(spacing: 6) {
            ForEach(group.variants, id: \.token) { variant in
                VariantCapsule(
                    variant: variant,
                    active: variant.token == currentToken,
                    resolving: store.resolvingTrackToken == variant.token
                )
            }
        }
    }

    private var trailingView: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(primary.duration.isEmpty ? "--:--" : primary.duration)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.subtext)
            if !primary.fileSize.isEmpty {
                Text(primary.fileSize)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext.opacity(0.65))
            }
            if store.resolvingTrackToken == primary.token {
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
}

private struct VariantCapsule: View {
    @EnvironmentObject var store: PlayerStore
    let variant: Track
    let active: Bool
    let resolving: Bool

    private var title: String {
        variant.source.isEmpty ? "音源" : variant.source
    }

    var body: some View {
        Button {
            store.select(variant)
        } label: {
            HStack(spacing: 4) {
                if resolving {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(active ? Theme.ink : Theme.amber)
                }
                Text(title)
                if !variant.qualityLabel.isEmpty {
                    Text("·")
                    Text(variant.qualityLabel)
                }
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(active ? Theme.ink : Theme.amber)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(active ? Theme.amber : Theme.amber.opacity(0.14)))
            .overlay(Capsule().strokeBorder(Theme.amber.opacity(0.28), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}
