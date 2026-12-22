import SwiftUI
import SwiftData

@main
struct SocialWorksApp: App {
    @State private var store = SubscriptionStore()
    private let container = AppData.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task { await store.start() }
        }
        .modelContainer(container)

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(store)
                .frame(width: 520, height: 480)
        }
        #endif
    }
}
