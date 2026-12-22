import SwiftUI
import SwiftData
import SWCore

/// Bir müşterinin sayfası: içerikleri, planı ve hesapları.
struct ClientPageView: View {
    let client: Client
    /// Sayfa silinmeden hemen önce çağrılır; seçimi bırakmak için.
    let onDelete: () -> Void

    enum Tab: String, CaseIterable, Identifiable {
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
    @State private var tab = Tab.content
    @State private var sheet: Sheet?
    @State private var confirmDelete = false

    private var posts: [Post] { (client.posts ?? []).sorted { $0.createdAt > $1.createdAt } }
    private var planned: [Post] {
        posts.filter { $0.scheduledAt != nil }.sorted { $0.scheduledAt! < $1.scheduledAt! }
    }
    private var accounts: [SocialAccount] { (client.accounts ?? []).sorted { $0.connectedAt < $1.connectedAt } }

    var body: some View {
        List {
            Section {
                ClientLabel(client: client).font(.title2.bold())
                if client.isArchived {
                    Label("Bu sayfa arşivde. Yeni gönderi hazırlamak için arşivden çıkar.", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                }
                Picker("Bölüm", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            switch tab {
            case .content: Section { postRows(posts, empty: "Henüz içerik yok.") }
            case .schedule: scheduleSections
            case .accounts: accountSections
            }
        }
        .navigationTitle(client.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sheet = .newPost } label: { Label("Yeni gönderi", systemImage: "square.and.pencil") }
                    .disabled(client.isArchived)
            }
            ToolbarItem {
                Menu {
                    Button("Düzenle", systemImage: "pencil") { sheet = .edit }
                    Button(client.isArchived ? "Arşivden çıkar" : "Arşivle", systemImage: "archivebox") {
                        client.archivedAt = client.isArchived ? nil : .now
                        try? context.save()
                    }
                    Divider()
                    Button("Sayfayı sil…", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Label("Sayfa seçenekleri", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .newPost: ComposerView(client: client, post: nil)
            case .post(let post): ComposerView(client: client, post: post)
            case .edit: ClientEditorView(client: client)
            }
        }
        .alert("\(client.name) sayfası silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive) {
                onDelete()
                context.delete(client)
                try? context.save()
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("\(accounts.count) hesap ve \(posts.count) içerik kalıcı olarak silinir. Saklamak istersen sayfayı arşivleyebilirsin.")
        }
    }

    @ViewBuilder private func postRows(_ posts: [Post], empty: String = "") -> some View {
        if posts.isEmpty { Text(empty).foregroundStyle(.secondary) }
        ForEach(posts) { post in
            Button { sheet = .post(post) } label: { PostRow(post: post) }
                .buttonStyle(.plain)
                .disabled(client.isArchived)
                .contextMenu {
                    Button("Sil", systemImage: "trash", role: .destructive) {
                        context.delete(post)
                        try? context.save()
                    }
                }
        }
    }

    @ViewBuilder private var scheduleSections: some View {
        if planned.isEmpty {
            Section { postRows([], empty: "Planlanan içerik yok. Bir gönderiye tarih verince burada görünür.") }
        } else {
            let days = Dictionary(grouping: planned) { Calendar.current.startOfDay(for: $0.scheduledAt!) }
            ForEach(days.keys.sorted(), id: \.self) { day in
                Section(day.formatted(.dateTime.day().month(.wide).weekday(.wide).locale(.turkish))) {
                    postRows(days[day] ?? [])
                }
            }
        }
    }

    @ViewBuilder private var accountSections: some View {
        Section("Bağlı hesaplar") {
            if accounts.isEmpty { Text("Bu müşteriye henüz hesap bağlanmadı.").foregroundStyle(.secondary) }
            ForEach(accounts) { AccountLabel(account: $0) }
        }
        Section {
            ForEach(Platform.allCases) { p in
                HStack {
                    Label(p.displayName, systemImage: p.symbolName)
                    Spacer()
                    Button(p.isAvailable ? "Bağla" : "Yakında") {}.disabled(true)
                }
            }
        } header: {
            Text("Hesap bağla")
        } footer: {
            Text("Hesap bağlama, sunucu kurulunca açılacak.")
        }
    }
}

struct AccountLabel: View {
    let account: SocialAccount

    var body: some View {
        Label("\(account.platform.displayName) · @\(account.handle)", systemImage: account.platform.symbolName)
    }
}

struct PostRow: View {
    let post: Post

    private var status: String {
        switch post.status {
        case .draft: "Taslak"
        case .scheduled: "Planlandı"
        case .publishing: "Yayınlanıyor"
        case .published: "Yayınlandı"
        case .failed: "Yayınlanamadı"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(post.caption.isEmpty ? "Metinsiz gönderi" : post.caption).lineLimit(2)
            HStack(spacing: 8) {
                Text(status)
                if let date = post.scheduledAt {
                    Text(date.formatted(.dateTime.day().month().hour().minute().locale(.turkish)))
                }
                ForEach((post.targets ?? []).sorted { $0.platformRaw < $1.platformRaw }) { target in
                    Image(systemName: target.platform.symbolName).accessibilityLabel(target.platform.displayName)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension Locale {
    /// Arayüz metinleri şimdilik yalnızca Türkçe; tarihler de aynı dilde görünsün.
    static let turkish = Locale(identifier: "tr_TR")
}
