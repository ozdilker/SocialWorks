import SwiftUI
import SwiftData
import SWCore

enum Destination: Hashable {
    case overview, clients, calendar, settings
    case client(UUID)
}

struct RootView: View {
    @Query(sort: \Client.createdAt) private var clients: [Client]
    @Environment(BackendStore.self) private var backend
    @Environment(SubscriptionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var selection = Destination.overview
    @State private var isAddingClient = false

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if isCompact { compact } else { regular }
        }
        .environment(\.isCompact, isCompact)
        .preferredColorScheme(Paper.colorScheme)
        .tint(Paper.accent)
        .sheet(isPresented: $isAddingClient) {
            ClientEditorView(client: nil) { selection = .client($0.id) }
        }
        .task(id: SyncTrigger(isActive: scenePhase != .background, pulse: backend.pulse, user: backend.session?.userID)) {
            await follow()
        }
        .onChange(of: backend.session?.userID) { Task { try? await store.report(to: backend) } }
    }

    private struct SyncTrigger: Equatable { let isActive: Bool, pulse: Int, user: UUID? }

    /// Uygulama açıkken sunucuyla sessizce eşitler; paylaşım sürerken sık, diğer zamanlarda seyrek.
    /// Çevrimdışıyken cihazdaki veriyle devam edilir.
    private func follow() async {
        while !Task.isCancelled, scenePhase != .background, backend.isSignedIn {
            try? await backend.sync(context)
            let posts = (try? context.fetch(FetchDescriptor<Post>())) ?? []
            let isBusy = posts.contains { $0.status == .publishing || ($0.status == .scheduled && ($0.scheduledAt ?? .distantFuture) < .now + 60) }
            try? await Task.sleep(for: .seconds(isBusy ? 5 : 60))
        }
    }

    // MARK: Mac ve iPad

    private var regular: some View {
        HStack(spacing: 0) {
            Sidebar(clients: clients, selection: $selection) { isAddingClient = true }
                .frame(width: 216)
            page(selection)
        }
        .background { PaperLandscape().ignoresSafeArea() }
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 620)
        .ignoresSafeArea(edges: .top)
        #endif
    }

    // MARK: iPhone

    private var compact: some View {
        NavigationStack(path: clientPath) {
            page(rootTab)
                .background { PaperLandscape().ignoresSafeArea() }
                .navigationDestination(for: UUID.self) { id in
                    page(.client(id)).background { PaperLandscape().ignoresSafeArea() }
                }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar(selection: Binding(get: { rootTab }, set: { selection = $0 }))
        }
    }

    private var clientPath: Binding<[UUID]> {
        Binding(get: { if case .client(let id) = selection { [id] } else { [] } },
                set: { if $0.isEmpty { selection = .clients } })
    }

    private var rootTab: Destination {
        if case .client = selection { .clients } else { selection }
    }

    @ViewBuilder private func page(_ destination: Destination) -> some View {
        switch destination {
        case .overview: OverviewView(open: { selection = $0 }, addClient: { isAddingClient = true })
        case .clients: ClientsView(clients: clients, open: { selection = .client($0.id) }, add: { isAddingClient = true })
        case .calendar: CalendarView()
        case .settings: SettingsView()
        case .client(let id):
            if let client = clients.first(where: { $0.id == id }) {
                ClientPageView(client: client, onDelete: { selection = .clients }).id(id)
            } else {
                Color.clear
            }
        }
    }
}

private struct Sidebar: View {
    let clients: [Client]
    @Binding var selection: Destination
    let add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 38, weight: .light)).foregroundStyle(Paper.onBar)
                .frame(maxWidth: .infinity)
                .padding(.top, 72).padding(.bottom, 24)
                .accessibilityHidden(true)
            item(.overview, "Genel bakış", "house")
            item(.clients, "Müşteriler", "person.2")
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(clients.filter { !$0.isArchived }) { client in
                        row(.client(client.id)) { ClientLabel(client: client).font(.callout) }
                    }
                    Button(action: add) {
                        Label("Müşteri ekle", systemImage: "plus").font(.callout).padding(.horizontal, 12).padding(.vertical, 9)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(Paper.selection)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.leading, 12)
            item(.calendar, "Takvim", "calendar")
            item(.settings, "Ayarlar", "gearshape")
            VStack(spacing: 14) {
                Rectangle().fill(Paper.line).frame(height: 1)
                Text("Planla, paylaş,\nbüyüt.").font(.system(.body, design: .serif).italic())
                    .multilineTextAlignment(.center).foregroundStyle(Paper.onBar)
                Image(systemName: Paper.ornament).font(.title2).foregroundStyle(Paper.line)
            }
            .frame(maxWidth: .infinity).padding(.top, 16).padding(.bottom, 44)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.leading, Paper.floatingSidebar ? 10 : 0)
        .padding(.bottom, Paper.floatingSidebar ? 16 : 0)
        .background {
            let shape = Paper.floatingSidebar
                ? UnevenRoundedRectangle(cornerRadii: .init(topLeading: 26, bottomLeading: 26, bottomTrailing: 26, topTrailing: 26))
                : UnevenRoundedRectangle(cornerRadii: .init(bottomTrailing: 64, topTrailing: 64))
            shape.fill(LinearGradient(colors: [Paper.bar, Paper.barDeep], startPoint: .top, endPoint: .bottom))
                .overlay {
                    if Paper.floatingSidebar {
                        ForEach(0..<3) { i in
                            Hills(level: 0.82 + Double(i) * 0.06, height: 0.025, waves: 0.9, phase: Double(i) * 2.1)
                                .fill(Paper.accent.opacity(0.10)).stroke(Paper.barEdge.opacity(0.6))
                        }
                    }
                }
                .clipShape(shape)
                .overlay { shape.stroke(Paper.barEdge) }
                .shadow(color: .black.opacity(0.35), radius: 10, x: 3)
                .padding(.vertical, Paper.floatingSidebar ? 40 : 0)
                .padding(.leading, Paper.floatingSidebar ? 10 : 0)
                .ignoresSafeArea()
        }
    }

    private func item(_ destination: Destination, _ title: String, _ symbol: String) -> some View {
        row(destination) { Label(title, systemImage: symbol).font(.body.weight(.medium)) }
    }

    private func row(_ destination: Destination, @ViewBuilder label: () -> some View) -> some View {
        let isSelected = selection == destination
        return Button { selection = destination } label: {
            label()
                .lineLimit(1)
                .foregroundStyle(isSelected ? Paper.onSelection : Paper.onBar)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { if isSelected { RoundedRectangle(cornerRadius: 11).fill(Paper.selection).shadow(radius: 3, y: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct BottomBar: View {
    @Binding var selection: Destination
    private let items: [(Destination, String, String)] = [
        (.overview, "Genel bakış", "house"), (.clients, "Müşteriler", "person.2"),
        (.calendar, "Takvim", "calendar"), (.settings, "Ayarlar", "gearshape"),
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.0) { destination, title, symbol in
                let isSelected = selection == destination
                Button { selection = destination } label: {
                    VStack(spacing: 3) {
                        Image(systemName: symbol).font(.system(size: 18))
                        Text(title).font(.caption2).lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Paper.onSelection : Paper.onBar)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background { if isSelected { RoundedRectangle(cornerRadius: 14).fill(Paper.selection) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(6)
        .background(Paper.bar, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Paper.barEdge) }
        .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
        .padding(.horizontal, 14).padding(.top, 6)
    }
}
