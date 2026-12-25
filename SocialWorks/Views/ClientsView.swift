import SwiftUI
import SWCore

/// Müşteri sayfalarının listesi ve arşiv.
struct ClientsView: View {
    let clients: [Client]
    let open: (Client) -> Void
    let add: () -> Void

    var body: some View {
        let active = clients.filter { !$0.isArchived }, archived = clients.filter(\.isArchived)
        PaperPage(title: "Müşteriler", subtitle: "Her müşteriye ayrı sayfa") {
            Button(action: add) { Label("Müşteri ekle", systemImage: "plus") }
        } content: {
            if active.isEmpty {
                Text("Henüz müşteri eklemedin.").foregroundStyle(Paper.inkSoft).paperCard()
            }
            grid(active)
            if !archived.isEmpty {
                Text("Arşiv").font(Paper.title(24)).foregroundStyle(Paper.heading).padding(.top, 8)
                grid(archived).opacity(0.75)
            }
        }
    }

    private func grid(_ clients: [Client]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
            ForEach(clients) { client in
                Button { open(client) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            ClientLabel(client: client).font(.headline)
                            Text("\(client.accounts?.count ?? 0) hesap · \(client.posts?.count ?? 0) içerik")
                                .font(.subheadline).foregroundStyle(Paper.inkSoft)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Paper.heading)
                    }
                    .foregroundStyle(Paper.ink)
                    .paperCard()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
