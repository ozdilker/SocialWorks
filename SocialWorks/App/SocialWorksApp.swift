import SwiftUI
import SwiftData
import SWCore

@main
struct SocialWorksApp: App {
    @State private var store = SubscriptionStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task { await store.start() }
        }
        .modelContainer(for: SocialSchema.models)

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(store)
                .frame(width: 520, height: 480)
        }
        #endif
    }
}
