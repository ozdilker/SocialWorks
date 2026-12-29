import SwiftUI
import SwiftData
import SWCore

/// Bir müşterinin sayfası: içerikleri, planı ve hesapları.
struct ClientPageView: View {
    let client: Client
    /// Sayfa silinmeden hemen önce çağrılır; seçimi bırakmak için.
    let onDelete: () -> Void

    private enum Tab: String, CaseIterable, Identifiable {
        case content = "İçerikler", schedule = "Plan", accounts = "Hesaplar"
        var id: String { rawValue }
    }

    private enum Sheet: Identifiable {
        case newPost, post(Post), edit
        var id: String {
            switch self {
            case .newPost: "new"
            case .post(let post): post.id.uuidString
            case .edit: "edit"
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(BackendStore.self) private var backend
    @State private var tab = Tab.content
    @State private var sheet: Sheet?
    @State private var confirmDelete = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var posts: [Post] { (client.posts ?? []).sorted { $0.createdAt > $1.createdAt } }
    private var planned: [Post] { posts.filter { $0.scheduledAt != nil } }
    private var accountCount: Int { client.accounts?.count ?? 0 }

    var body: some View {
        PaperPage(title: client.name, subtitle: "Müşteri sayfası") {
            Button { sheet = .newPost } label: { Label("Yeni gönderi", systemImage: "square.and.pencil") }
                .disabled(client.isArchived)
            Menu {
                Button("Düzenle", systemImage: "pencil") { sheet = .edit }
                Button(client.isArchived ? "Arşivden çıkar" : "Arşivle", systemImage: "archivebox") {
                    run { try await backend.setArchived(client, !client.isArchived) }
                }
                Divider()
                Button("Sayfayı sil…", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: {
                Label("Seçenekler", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(isWorking)
        } content: {
            if client.isArchived {
                Label("Bu sayfa arşivde. Yeni gönderi hazırlamak için arşivden çıkar.", systemImage: "archivebox")
                    .foregroundStyle(Paper.inkSoft).paperCard()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                StatCard(title: "İçerik", value: posts.count, symbol: "doc.text.fill", tint: client.color.color)
                StatCard(title: "Planlı", value: planned.count, symbol: "clock", tint: client.color.color)
                StatCard(title: "Hesap", value: accountCount, symbol: "link", tint: client.color.color)
            }
            tabs
            switch tab {
            case .content:
                PaperPanel(title: "İçerikler", symbol: "doc.text") {
                    if posts.isEmpty { Text("Henüz içerik yok.").foregroundStyle(Paper.inkSoft) }
                    PostList(posts: posts, open: { sheet = .post($0) }, delete: delete)
                }
                .disabled(client.isArchived)
            case .schedule:
                if planned.isEmpty {
                    Text("Planlanan içerik yok. Bir gönderiye tarih verince burada görünür.").foregroundStyle(Paper.inkSoft).paperCard()
                }
                ScheduleDays(posts: planned, open: { sheet = .post($0) }, delete: delete).disabled(client.isArchived)
            case .accounts:
                ClientAccountsView(client: client)
            }
        }
        #if os(iOS)
        .navigationTitle(client.name)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text("") } }
        #endif
        .sheet(item: $sheet) { item in
            switch item {
            case .newPost: ComposerView(client: client, post: nil)
            case .post(let post): PostSheet(post: post)
            case .edit: ClientEditorView(client: client)
            }
        }
        .alert("\(client.name) sayfası silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive) {
                run {
                    try await backend.deleteRemote(client)
                    onDelete()
                    context.delete(client)
                    try context.save()
                }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("\(accountCount) hesap bağlantısı ve \(posts.count) içerik kalıcı olarak silinir; planlı gönderiler paylaşılmaz. Saklamak istersen sayfayı arşivleyebilirsin.")
        }
        .errorAlert($errorMessage)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { item in
                Button { tab = item } label: {
                    Text(item.rawValue).font(.subheadline.weight(.medium))
                        .foregroundStyle(tab == item ? Paper.onSelection : Paper.onBar)
                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                        .background { if tab == item { RoundedRectangle(cornerRadius: 11).fill(Paper.selection) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
        .padding(5)
        .background(Paper.bar, in: .rect(cornerRadius: 15))
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(Paper.barEdge) }
        .shadow(color: Paper.shadow, radius: 6, y: 3)
    }

    private func delete(_ post: Post) {
        run { try await backend.delete(post, context: context) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await work() } catch { errorMessage = error.localizedDescription }
        }
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("İşlem tamamlanamadı", isPresented: Binding(get: { message.wrappedValue != nil },
                                                          set: { if !$0 { message.wrappedValue = nil } })) {
            Button("Tamam") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
