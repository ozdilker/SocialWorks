import SwiftUI
import SWCore

enum AppSection: String, CaseIterable, Identifiable {
    case compose, calendar, accounts, settings
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .compose: "Oluştur"
        case .calendar: "Takvim"
        case .accounts: "Hesaplar"
        case .settings: "Ayarlar"
        }
    }

    var symbol: String {
        switch self {
        case .compose: "square.and.pencil"
        case .calendar: "calendar"
        case .accounts: "person.crop.circle.badge.plus"
        case .settings: "gearshape"
        }
    }
}

struct RootView: View {
    @State private var selection: AppSection? = .compose

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationTitle("SocialWorks")
        } detail: {
            switch selection ?? .compose {
            case .compose: ComposerView()
            case .calendar: CalendarPlaceholderView()
            case .accounts: AccountsView()
            case .settings: SettingsView()
            }
        }
    }
}

struct CalendarPlaceholderView: View {
    var body: some View {
        ContentUnavailableView("Takvim", systemImage: "calendar",
                               description: Text("Zamanlanmış gönderiler burada görünecek."))
    }
}
