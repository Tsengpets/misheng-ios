import SwiftUI
struct NowPlayingView: View {
@EnvironmentObject var store: PlayerStore
var body: some View {
ZStack {
Color.black.ignoresSafeArea()
if store.currentTrack != nil {
FoliaStageView(store: store)
.ignoresSafeArea()
} else {
VStack(spacing: 12) {
Image(systemName: "music.note")
.font(.system(size: 34, weight: .semibold))
.foregroundStyle(Theme.subtext)
Text("还没有正在播放的歌曲")
.font(.system(size: 14, weight: .semibold, design: .rounded))
.foregroundStyle(Theme.subtext)
}
}
if let toast = store.toast {
Text(toast)
.font(.system(size: 13, weight: .semibold, design: .rounded))
.foregroundStyle(.white)
.multilineTextAlignment(.center)
.padding(.horizontal, 16)
.padding(.vertical, 10)
.background(Capsule().fill(Color.black.opacity(0.62)))
.overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
.backdropBlurCard()
.frame(maxHeight: .infinity, alignment: .top)
.padding(.top, 72)
.padding(.horizontal, 26)
.transition(.opacity)
.allowsHitTesting(false)
}
}
.statusBarHidden(true)
.persistentSystemOverlays(.hidden)
.animation(.easeInOut(duration: 0.2), value: store.toast)
}
}
private extension View {
@ViewBuilder
func backdropBlurCard() -> some View {
if #available(iOS 17.0, *) {
self.background(.ultraThinMaterial, in: Capsule())
} else {
self
}
}
}
