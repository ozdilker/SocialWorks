import SwiftUI
import SwiftData

@main
struct SocialWorksApp: App {
    @State private var store = SubscriptionStore()
    @State private var backend = BackendStore()
    private let container = AppData.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(backend)
                .task { await store.start(backend) }
        }
        .modelContainer(container)
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 860)
        #endif

        #if os(macOS)
        Settings {
            SettingsView(isSettingsWindow: true)
                .environment(store)
                .environment(backend)
                .preferredColorScheme(Paper.colorScheme)
                .frame(width: 560, height: 640)
        }
        .modelContainer(container)
        #endif
    }
}
