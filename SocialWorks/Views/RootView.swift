import SwiftUI
import SwiftData
import SWCore

enum SidebarItem: Hashable {
    case calendar, settings
    case client(UUID)
}

struct RootView: View {
    @Query(sort: \Client.createdAt) private var clients: [Client]
    @State private var selection: SidebarItem?
    @State private var isAddingClient = false
    @State private var showArchived = false

    private var active: [Client] { clients.filter { !$0.isArchived } }
    private var archived: [Client] { clients.filter(\.isArchived) }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Müşteriler") {
                    ForEach(active) { client in
                        ClientLabel(client: client).tag(SidebarItem.client(client.id))
                    }
                    Button { isAddingClient = true } label: {
                        Label("Müşteri ekle", systemImage: "plus")
                    }
                    #if os(macOS)
                    .buttonStyle(.plain)
                    #endif
                }
                if !archived.isEmpty {
                    Section {
                        DisclosureGroup("Arşiv (\(archived.count))", isExpanded: $showArchived) {
                            ForEach(archived) { client in
                                ClientLabel(client: client).tag(SidebarItem.client(client.id))
                            }
                        }
                    }
                }
                Section("Genel") {
                    Label("Takvim", systemImage: "calendar").tag(SidebarItem.calendar)
                    Label("Ayarlar", systemImage: "gearshape").tag(SidebarItem.settings)
                }
            }
            .navigationTitle("SocialWorks")
        } detail: {
            NavigationStack { detail }
        }
        .sheet(isPresented: $isAddingClient) {
            ClientEditorView(client: nil) { selection = .client($0.id) }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .calendar:
            ContentUnavailableView("Ortak takvim", systemImage: "calendar",
                                   description: Text("Tüm müşterilerin planı burada tek ekranda görünecek. Şimdilik her müşterinin planı kendi sayfasında."))
        case .settings:
            SettingsView()
        case .client(let id):
            if let client = clients.first(where: { $0.id == id }) {
                ClientPageView(client: client, onDelete: { selection = nil }).id(id)
            } else {
                welcome
            }
        case nil:
            welcome
        }
    }

    @ViewBuilder private var welcome: some View {
        if active.isEmpty {
            ContentUnavailableView {
                Label("İlk müşterini ekle", systemImage: "person.2.crop.square.stack")
            } description: {
                Text("Her müşterin için ayrı bir sayfa açarsın. Hesapları, içerikleri ve planı o sayfada durur.")
            } actions: {
                Button("Müşteri ekle") { isAddingClient = true }.buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView("Bir müşteri seç", systemImage: "sidebar.left",
                                   description: Text("Hesaplar, içerikler ve plan müşterinin sayfasında."))
        }
    }
}
