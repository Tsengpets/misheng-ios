import SwiftUI

enum Theme {
    static let bgTop = Color(red: 0.075, green: 0.055, blue: 0.052)
    static let bgMid = Color(red: 0.13, green: 0.075, blue: 0.065)
    static let bgBottom = Color(red: 0.18, green: 0.085, blue: 0.075)
    static let amber = Color(red: 1.0, green: 0.706, blue: 0.42)
    static let coral = Color(red: 1.0, green: 0.42, blue: 0.616)
    static let peach = Color(red: 1.0, green: 0.86, blue: 0.72)
    static let text = Color(red: 1.0, green: 0.965, blue: 0.935)
    static let subtext = Color(red: 0.78, green: 0.70, blue: 0.66)
    static let hairline = Color.white.opacity(0.08)
    static let card = Color.white.opacity(0.055)
    static let ink = Color(red: 0.16, green: 0.08, blue: 0.06)

    static var accent: LinearGradient {
        LinearGradient(colors: [amber, coral], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var background: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgMid, bgBottom], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(amber.opacity(0.16))
                .frame(width: 380, height: 380)
                .blur(radius: 110)
                .offset(x: -130, y: -300)
            Circle()
                .fill(coral.opacity(0.14))
                .frame(width: 340, height: 340)
                .blur(radius: 120)
                .offset(x: 150, y: 320)
        }
        .ignoresSafeArea()
    }
}

struct GlassBackground: ViewModifier {
    var cornerRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Theme.card)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 22) -> some View {
        modifier(GlassBackground(cornerRadius: cornerRadius))
    }
}

struct Pill: View {
    let text: String
    var tint: Color = Theme.amber

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.14)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.8))
    }
}

struct CoverImage: View {
    let url: URL?
    var size: CGFloat = 56
    var cornerRadius: CGFloat = 14

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(LinearGradient(colors: [Theme.amber.opacity(0.35), Theme.coral.opacity(0.28)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "music.note")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(Theme.peach.opacity(0.9))
            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.8)
        )
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let s = Int(seconds.rounded(.down))
    return String(format: "%d:%02d", s / 60, s % 60)
}
