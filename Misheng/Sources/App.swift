import SwiftUI

@main
struct MishengApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = PlayerStore()
    @StateObject private var library = PlaylistLibraryStore()
    @StateObject private var downloads = DownloadStore.shared
    @StateObject private var daily = QQDailyService.shared
    @StateObject private var localFiles = LocalFileLibrary.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(daily)
                .environmentObject(localFiles)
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
