import SwiftUI

@main
struct MishengApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = PlayerStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.amber)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.refreshConnection()
                    }
                }
        }
    }
}
