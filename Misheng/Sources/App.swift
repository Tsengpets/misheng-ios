import SwiftUI

@main
struct MishengApp: App {
    @StateObject private var store = PlayerStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.amber)
        }
    }
}
